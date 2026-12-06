-- Defense in depth: affiliate operational data is never accessed by the anon role.
-- Authenticated access remains governed by direction-scoped RLS policies.
-- Edge Functions use the server-side Supabase secret key and are unaffected.
REVOKE ALL PRIVILEGES ON TABLE
  public.affiliate_advertisers,
  public.affiliate_applications,
  public.affiliate_campaigns,
  public.affiliate_clicks,
  public.affiliate_commissions,
  public.affiliate_content,
  public.affiliate_conversions,
  public.affiliate_expenses,
  public.affiliate_networks,
  public.affiliate_offers,
  public.affiliate_payouts,
  public.affiliate_programs,
  public.affiliate_tracking_links
FROM anon;
