const MESSAGES: Record<string, string> = {
  invalid_credentials: "E-mail ou mot de passe incorrect.",
  wrong_password: "Mot de passe incorrect.",
  email_not_confirmed: "Ton adresse n'est pas encore confirmée. Ouvre le lien reçu par e-mail.",
  over_request_rate_limit: "Trop de tentatives. Patiente quelques minutes avant de réessayer.",
  over_email_send_rate_limit: "Trop d'e-mails demandés. Patiente un peu avant de réessayer.",
  weak_password: "Ce mot de passe est trop facile à deviner. Choisis-en un plus long.",
  same_password: "Ce mot de passe est déjà le tien. Choisis-en un nouveau.",
  otp_expired: "Ce lien a expiré ou a déjà servi.",
  email_address_invalid: "Cette adresse e-mail n'est pas acceptée.",
  email_address_not_authorized: "L'envoi d'e-mails n'est pas encore ouvert à cette adresse.",
  signup_disabled: "Les inscriptions sont fermées pour le moment.",
  user_already_exists: "Un compte existe déjà avec cette adresse. Connecte-toi.",
  email_exists: "Un compte existe déjà avec cette adresse. Connecte-toi.",
};

/** Traduit une erreur Supabase Auth en message utile, sans détail technique. */
export function authErrorMessage(error: { code?: string }) {
  return (
    MESSAGES[error.code ?? ""] ?? "Le service ne répond pas. Vérifie ta connexion et réessaie."
  );
}
