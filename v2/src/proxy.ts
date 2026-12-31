import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { buildCsp } from "@/lib/csp";
import { getEnv, isConfigured } from "@/lib/env";
import { isGuestOnlyPath, isPublicPath } from "@/lib/routes";

/**
 * S'exécute avant chaque page : renouvelle la session, bloque les pages privées
 * et pose la politique de sécurité du contenu. Ce n'est qu'un premier filtre :
 * chaque page revérifie la session, et la base applique RLS.
 */
export async function proxy(request: NextRequest) {
  if (!isConfigured) {
    return new NextResponse(
      "Oz Vocab n'est pas encore configuré : il manque les variables Supabase (voir docs/installation.md).",
      { status: 503, headers: { "content-type": "text/plain; charset=utf-8" } },
    );
  }

  const { supabaseUrl, supabaseKey } = getEnv();
  const nonce = Buffer.from(crypto.randomUUID()).toString("base64");
  const csp = buildCsp(nonce, supabaseUrl, process.env.NODE_ENV === "development");

  const nextResponse = () => {
    const headers = new Headers(request.headers);
    headers.set("Content-Security-Policy", csp);
    return NextResponse.next({ request: { headers } });
  };
  let response = nextResponse();

  const supabase = createServerClient(supabaseUrl, supabaseKey, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll(items, headers) {
        items.forEach(({ name, value }) => request.cookies.set(name, value));
        response = nextResponse();
        items.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
        // Interdit aux CDN de garder une réponse qui contient une session.
        Object.entries(headers).forEach(([key, value]) => response.headers.set(key, value));
      },
    },
  });

  const { data } = await supabase.auth.getClaims();
  const isSignedIn = Boolean(data?.claims);
  // Pendant un essai, on peut encore créer un compte ou se connecter au sien.
  const hasAccount = isSignedIn && data?.claims.is_anonymous !== true;
  const { pathname, search } = request.nextUrl;

  let destination: URL | null = null;
  // Sur la version d'essai, on arrive directement à l'accueil, avec un profil de démonstration.
  const opensDemo = process.env.VERCEL_ENV === "preview" && (pathname === "/" || !isPublicPath(pathname));
  if (opensDemo && !isSignedIn) {
    destination = new URL("/essai", request.url);
    if (pathname !== "/" && pathname !== "/dashboard") destination.searchParams.set("vers", pathname + search);
  } else if (opensDemo && pathname === "/") {
    destination = new URL("/dashboard", request.url);
  } else if (!isSignedIn && !isPublicPath(pathname)) {
    destination = new URL("/login", request.url);
    if (pathname !== "/dashboard") destination.searchParams.set("next", pathname + search);
  } else if (hasAccount && isGuestOnlyPath(pathname)) {
    destination = new URL("/dashboard", request.url);
  }

  if (destination) {
    const redirect = NextResponse.redirect(destination);
    response.cookies.getAll().forEach((cookie) => redirect.cookies.set(cookie));
    redirect.headers.set("Cache-Control", "private, no-store");
    return redirect;
  }

  response.headers.set("Content-Security-Policy", csp);
  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|icons/|audio/|manifest.webmanifest|icon.svg|apple-icon.png).*)"],
};
