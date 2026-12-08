-- G11 read-only legacy row manifest.
-- Execute only in a read-only transaction. Outputs identifiers and relationship IDs only:
-- no names, contact details, notes, financial values, tokens, or credentials.
BEGIN READ ONLY;
WITH rows AS (
 SELECT 'affiliate_programs'::text source_table,id source_id,direction_id,
        network_id,advertiser_id,NULL::uuid program_id,NULL::uuid offer_id,NULL::uuid campaign_id FROM public.affiliate_programs
 UNION ALL SELECT 'affiliate_offers',id,direction_id,NULL,NULL,program_id,NULL,NULL FROM public.affiliate_offers
 UNION ALL SELECT 'affiliate_advertisers',id,direction_id,NULL,NULL,NULL,NULL,NULL FROM public.affiliate_advertisers
 UNION ALL SELECT 'affiliate_networks',id,direction_id,NULL,NULL,NULL,NULL,NULL FROM public.affiliate_networks
 UNION ALL SELECT 'affiliate_campaigns',id,direction_id,NULL,NULL,NULL,offer_id,NULL FROM public.affiliate_campaigns
 UNION ALL SELECT 'affiliate_content',id,direction_id,NULL,NULL,NULL,offer_id,campaign_id FROM public.affiliate_content
 UNION ALL SELECT 'affiliate_applications',id,direction_id,network_id,NULL,program_id,NULL,NULL FROM public.affiliate_applications
 UNION ALL SELECT 'affiliate_payout_routes',id,direction_id,NULL,NULL,NULL,NULL,NULL FROM public.affiliate_payout_routes
)
SELECT r.source_table,r.source_id,d.code AS direction_code,
       'pending'::text AS mapping_status,
       NULL::uuid AS target_workspace_id,
       r.network_id,r.advertiser_id,r.program_id,r.offer_id,r.campaign_id
FROM rows r
JOIN public.directions d ON d.id=r.direction_id
ORDER BY r.source_table,r.source_id;
ROLLBACK;
