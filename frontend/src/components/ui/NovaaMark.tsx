/** Shared Novaa identity, rendered inline so custom panel base paths stay supported. */
export default function NovaaMark({ className }: { className?: string }) {
  return (
    <svg
      className={className}
      viewBox="0 0 48 48"
      width="48"
      height="48"
      aria-hidden="true"
      focusable="false"
    >
      <rect width="48" height="48" rx="13" fill="#5737c7" />
      <path
        d="M13 34V14L35 34V14"
        fill="none"
        stroke="#fff"
        strokeWidth="4.5"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <circle cx="35" cy="14" r="2.6" fill="#d8caff" />
    </svg>
  );
}
