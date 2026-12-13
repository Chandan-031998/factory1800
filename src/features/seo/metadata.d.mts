type Page = [heading: string, title: string, description: string]
export const config: {
  origin: string; brand: string; websiteNames: string[]; parent: string; parentUrl: string; legalName: string;
  facebook: string; instagram: string; tagline: string; socialImage: string; logo: string; navigation: Record<string,string>;
  categories: Record<string,Page>; pages: Record<string,Page>; redirects: Record<string,string>; privatePages: Record<string,string>;
}
export type PageOverride = { title?: string; description?: string; image?: string; noindex?: boolean }
export type SeoSettings = { pages?: Record<string,PageOverride>; socialImage?: string; favicon?: string; redirects?: Record<string,string> }
export type Crumb = { name: string; path: string }
type Product = { name: string; description: string; fabric?: string; colour?: string; occasion?: string; price: number;
  available: boolean; images?: string[]; externalId?: string; variants?: { available: boolean; sku?: string; price: number }[] }
type Details = { title?: string; description?: string; heading?: string; noindex?: boolean; image?: string; imageAlt?: string; type?: string }
type SocialProfiles = { instagram?: string; facebook?: string; pinterest?: string; youtube?: string }
export function instagramProfile(value?:string): string
export function socialProfiles(business?:SocialProfiles): [name:string,url:string][]
type Business = SocialProfiles & { registered_office?: string; support_email?: string; support_mobile?: string; telephone?: string; grievance_email?: string; grievance_mobile?: string; grievance_telephone?: string }
type Metadata = { path:string; title:string; description:string; heading:string; canonical:string; robots:string; image:string; imageAlt:string; siteName:string; locale:string; type:string; noindex:boolean; business:Business }
export function cleanPath(path:string): string
export function pathMeta(path:string): Page | undefined
export function privatePath(path:string): boolean
export function categoryPath(category?: string): string
export function textSummary(value?:unknown): string
export function productDescription(product:Product): string
export function safeImage(value:unknown,fallback?:string): string
export function makeMetadata(path:string, details?:Details,business?:Business,settings?:SeoSettings):Metadata
export type SchemaDetails = { product?:Product; category?:boolean; items?:{slug:string;name:string}[];breadcrumbs?:Crumb[] }
export function makeSchema(meta:Metadata,details?:SchemaDetails):unknown
export function headFields(meta:Metadata):Record<string,string | undefined>
