const PUBLIC_PATHS = ["/", "/login", "/signup", "/forgot-password", "/privacy", "/essai"];
const GUEST_ONLY_PATHS = ["/login", "/signup", "/forgot-password"];

export function isPublicPath(pathname: string) {
  return PUBLIC_PATHS.includes(pathname) || pathname.startsWith("/auth/");
}

export function isGuestOnlyPath(pathname: string) {
  return GUEST_ONLY_PATHS.includes(pathname);
}

/** N'accepte qu'un chemin interne, pour empêcher une redirection vers un autre site. */
export function safeNextPath(value: string | null | undefined, fallback = "/dashboard") {
  if (!value || !value.startsWith("/")) return fallback;
  try {
    const url = new URL(value, "http://internal.invalid");
    if (url.origin !== "http://internal.invalid") return fallback;
    return url.pathname + url.search;
  } catch {
    return fallback;
  }
}
