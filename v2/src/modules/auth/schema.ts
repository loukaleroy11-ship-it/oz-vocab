import { z } from "zod";

export const PASSWORD_MIN_LENGTH = 10;

const email = z.string().trim().pipe(z.email("Indique une adresse e-mail valide."));
export const newPassword = z
  .string()
  .min(PASSWORD_MIN_LENGTH, `Utilise au moins ${PASSWORD_MIN_LENGTH} caractères.`)
  // Limite de bcrypt : au-delà de 72 octets, le mot de passe serait refusé.
  .refine((value) => new TextEncoder().encode(value).length <= 72, "Ce mot de passe est trop long.");

export const loginSchema = z.object({
  email,
  password: z.string().min(1, "Indique ton mot de passe."),
});
export const signupSchema = z.object({ email, password: newPassword });
export const emailSchema = z.object({ email });
export const newPasswordSchema = z.object({ password: newPassword });
export const changePasswordSchema = z.object({
  currentPassword: z.string().min(1, "Indique ton mot de passe actuel."),
  password: newPassword,
});
export const deleteAccountSchema = z.object({
  password: z.string().min(1, "Indique ton mot de passe."),
});
