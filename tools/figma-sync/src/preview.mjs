/**
 * Renders screen specs to standalone HTML.
 *
 * Figma's image endpoint is rate limited to days at a time on the free tier, so
 * reference renders cannot be relied on. Every screen spec already carries absolute
 * geometry, fills, radii, effects and text, which is enough to reconstruct a faithful
 * preview locally and for free. This doubles as a check on the extractor: if a preview
 * looks wrong, the spec that screens are built from is wrong too.
 */

const esc = (s) =>
  String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

const px = (n) => `${n ?? 0}px`;

function fillToCss(fills, imageBase) {
  const fill = fills?.[0];
  if (!fill) return null;
  if (fill.type === 'solid') return `background:${fill.color}`;
  if (fill.type === 'image') {
    return `background-image:url('${imageBase}/${fill.imageRef}.png');background-size:${
      fill.scaleMode === 'FIT' ? 'contain' : 'cover'
    };background-position:center;background-repeat:no-repeat`;
  }
  if (fill.type === 'gradient') {
    const stops = fill.stops.map((s) => `${s.color} ${Math.round(s.position * 100)}%`).join(',');
    return `background:linear-gradient(180deg,${stops})`;
  }
  return null;
}

function radiusToCss(radius) {
  if (radius === undefined) return null;
  return Array.isArray(radius)
    ? `border-radius:${radius.map(px).join(' ')}`
    : `border-radius:${px(radius)}`;
}

function nodeToHtml(node, imageBase) {
  if (node.hidden) return '';
  const style = [
    'position:absolute',
    `left:${px(node.x)}`,
    `top:${px(node.y)}`,
    `width:${px(node.w)}`,
    `height:${px(node.h)}`,
  ];

  const bg = fillToCss(node.fills, imageBase);
  const isText = Boolean(node.text);
  if (bg && !isText) style.push(bg);
  if (node.opacity !== undefined) style.push(`opacity:${node.opacity}`);

  const radius = radiusToCss(node.radius);
  if (radius) style.push(radius);

  const stroke = node.strokes?.[0];
  if (stroke?.type === 'solid') {
    style.push(`box-sizing:border-box;border:${px(node.strokeWeight || 1)} solid ${stroke.color}`);
  }
  if (node.clip) style.push('overflow:hidden');

  const shadow = node.effects?.filter((e) => e.type === 'DROP_SHADOW') ?? [];
  if (shadow.length) {
    style.push(
      `box-shadow:${shadow
        .map((e) => `${px(e.offset?.[0])} ${px(e.offset?.[1])} ${px(e.radius)} ${px(e.spread)} ${e.color}`)
        .join(',')}`,
    );
  }

  let inner = '';
  if (isText) {
    const f = node.text.font ?? {};
    const color = node.fills?.find((x) => x.type === 'solid')?.color ?? '#ffffff';
    style.push(
      `color:${color}`,
      `font-family:'${f.family ?? 'Inter'}',sans-serif`,
      `font-size:${px(f.size)}`,
      `font-weight:${f.weight ?? 400}`,
      `line-height:${px(f.lineHeight ?? f.size)}`,
      f.letterSpacing ? `letter-spacing:${px(f.letterSpacing)}` : '',
      `text-align:${(f.align ?? 'LEFT').toLowerCase()}`,
      'white-space:pre-wrap',
      'display:flex',
      `align-items:${f.valign === 'CENTER' ? 'center' : f.valign === 'BOTTOM' ? 'flex-end' : 'flex-start'}`,
      `justify-content:${f.align === 'CENTER' ? 'center' : f.align === 'RIGHT' ? 'flex-end' : 'flex-start'}`,
    );
    inner = esc(node.text.characters ?? '');
  }

  const children = (node.children ?? []).map((c) => nodeToHtml(c, imageBase)).join('');
  return `<div data-name="${esc(node.name)}" style="${style.filter(Boolean).join(';')}">${inner}${children}</div>`;
}

/** One self-contained HTML page showing every screen of one app as a wall of frames. */
export function renderAppPreview(app, screens, { imageBase = '../assets/images' } = {}) {
  const cards = screens
    .map((screen) => {
      const bg = fillToCss(screen.background, imageBase) ?? 'background:#111111';
      const body = (screen.tree.children ?? []).map((c) => nodeToHtml(c, imageBase)).join('');
      return `<figure class="card">
  <figcaption>${esc(screen.name)}<span>${screen.slug} &middot; ${screen.width}x${screen.height}</span></figcaption>
  <div class="frame" style="width:${px(screen.width)};height:${px(screen.height)};${bg}">${body}</div>
</figure>`;
    })
    .join('\n');

  return `<!doctype html>
<meta charset="utf-8">
<title>Starpoint Discard preview: ${esc(app)}</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<style>
  body { margin:0; padding:24px; background:#0a0a0a; color:#eaeaea;
         font:14px/1.4 Inter,system-ui,sans-serif; }
  h1 { font-size:20px; margin:0 0 4px; }
  p.note { color:#9a9a9a; margin:0 0 24px; }
  .wall { display:flex; flex-wrap:wrap; gap:32px; align-items:flex-start; }
  .card { margin:0; }
  figcaption { display:flex; flex-direction:column; gap:2px; margin-bottom:8px;
               font-weight:600; }
  figcaption span { font-weight:400; font-size:11px; color:#8a8a8a; }
  .frame { position:relative; overflow:hidden; border-radius:12px;
           box-shadow:0 8px 32px rgba(0,0,0,.6); }
</style>
<h1>Starpoint Discard: ${esc(app)} (${screens.length} screens)</h1>
<p class="note">Rebuilt locally from design/screens/*.json. Fonts fall back to a system
face unless Inter, Poppins and Montserrat are installed, so type may shift slightly.</p>
<div class="wall">
${cards}
</div>
`;
}
