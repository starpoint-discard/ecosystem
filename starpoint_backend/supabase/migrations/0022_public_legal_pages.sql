-- Legal copy has to be readable before you have an account.
--
-- The sign up screen asks for agreement to "Legal and Terms" and the "Security
-- and Privacy Policy" and links to both. `content_pages_read_published` is
-- granted `to authenticated`, so an anonymous visitor reading those links got
-- an empty result and the screen reported "That page is not available yet".
--
-- Which is backwards, and not only as interface design: asking somebody to
-- accept terms they are not permitted to read until after they have accepted
-- them is not a defensible consent flow.
--
-- Scoped deliberately. Anonymous read covers published pages addressed to
-- everyone, which is what the pre-auth screens link to. `rider_guide` carries
-- audience 'rider' and stays behind sign in, and the existing authenticated
-- policy still handles audience matching and the admin view of unpublished
-- drafts.

create policy content_pages_read_public on public.content_pages
  for select to anon
  using (is_published and audience = 'all');
