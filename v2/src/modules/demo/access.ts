import "server-only";

/** Version d'essai publiée par Vercel, à côté du site officiel. */
export const isPreview = () => process.env.VERCEL_ENV === "preview";

/** Les profils de démonstration n'existent que sur la version d'essai, jamais sur le site officiel. OZ_DEMO sert aux tests. */
export const isDemoOpen = () => isPreview() || process.env.OZ_DEMO === "oui";
