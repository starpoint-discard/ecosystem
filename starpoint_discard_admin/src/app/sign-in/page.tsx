import { SignInForm } from '@/features/auth/ui/sign-in-form';

export default function SignInPage() {
  return (
    <div className="mx-auto max-w-sm">
      <h1 className="text-2xl font-extrabold">Starpoint Discard</h1>
      <p className="mt-1 mb-8 text-sm text-[var(--spd-color-text-secondary)]">
        Operations console. Administrator accounts only.
      </p>
      <SignInForm />
    </div>
  );
}
