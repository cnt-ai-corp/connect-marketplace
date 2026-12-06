/**
 * Base for documentation links surfaced in the dashboard.
 *
 * Kept in one place so a docs restructure, a domain change or a locale prefix
 * is a single edit rather than a sweep through every table and settings page.
 */
export const DOCS_BASE_URL = 'https://cnt.me'

/**
 * The community link the account menu offers, kept here for the same reason
 * as the docs base: one edit if a domain moves.
 */
export const COMMUNITY_URL = 'https://cnt.me'
/** No longer linked from the account menu; kept for plugins that import it. */
export const CONTACT_URL = 'https://cnt.me'

/**
 * Resolves a documentation path to a full URL.
 *
 * Connect Market has no public docs site yet, so every path resolves to the
 * home page. An absolute URL is still returned untouched, so a plugin can
 * point at its own documentation.
 *
 * @param path - `'catalogs'`, `'developer/providers/erp'`, or a full URL
 * @returns the URL to link to
 */
export function docsUrl(path: string): string {
  if (/^https?:\/\//.test(path)) return path

  return DOCS_BASE_URL
}
