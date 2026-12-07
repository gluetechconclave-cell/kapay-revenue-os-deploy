export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "17.1"
  }
  public: {
    Tables: {
      accounts: {
        Row: {
          city: string | null
          company_size: string | null
          country: string | null
          created_at: string
          created_by: string | null
          id: string
          industry: string | null
          name: string
          notes: string | null
          status: string
          updated_at: string
          website: string | null
        }
        ComputedFields: never
        Insert: {
          city?: string | null
          company_size?: string | null
          country?: string | null
          created_at?: string
          created_by?: string | null
          id?: string
          industry?: string | null
          name: string
          notes?: string | null
          status?: string
          updated_at?: string
          website?: string | null
        }
        Update: {
          city?: string | null
          company_size?: string | null
          country?: string | null
          created_at?: string
          created_by?: string | null
          id?: string
          industry?: string | null
          name?: string
          notes?: string | null
          status?: string
          updated_at?: string
          website?: string | null
        }
        Relationships: []
      }
      activities: {
        Row: {
          account_id: string | null
          activity_type: string
          contact_id: string | null
          created_at: string
          created_by: string | null
          details: string | null
          direction_id: string
          id: string
          occurred_at: string
          opportunity_id: string | null
          subject: string
        }
        ComputedFields: never
        Insert: {
          account_id?: string | null
          activity_type: string
          contact_id?: string | null
          created_at?: string
          created_by?: string | null
          details?: string | null
          direction_id: string
          id?: string
          occurred_at?: string
          opportunity_id?: string | null
          subject: string
        }
        Update: {
          account_id?: string | null
          activity_type?: string
          contact_id?: string | null
          created_at?: string
          created_by?: string | null
          details?: string | null
          direction_id?: string
          id?: string
          occurred_at?: string
          opportunity_id?: string | null
          subject?: string
        }
        Relationships: [
          {
            foreignKeyName: "activities_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "activities_contact_id_fkey"
            columns: ["contact_id"]
            isOneToOne: false
            referencedRelation: "contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "activities_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "activities_opportunity_id_fkey"
            columns: ["opportunity_id"]
            isOneToOne: false
            referencedRelation: "opportunities"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_advertisers: {
        Row: {
          contact_email: string | null
          contact_name: string | null
          country: string | null
          created_at: string
          created_by: string | null
          direction_id: string
          id: string
          industry: string | null
          name: string
          notes: string | null
          source_url: string | null
          status: string
          updated_at: string
          website: string | null
        }
        ComputedFields: never
        Insert: {
          contact_email?: string | null
          contact_name?: string | null
          country?: string | null
          created_at?: string
          created_by?: string | null
          direction_id: string
          id?: string
          industry?: string | null
          name: string
          notes?: string | null
          source_url?: string | null
          status?: string
          updated_at?: string
          website?: string | null
        }
        Update: {
          contact_email?: string | null
          contact_name?: string | null
          country?: string | null
          created_at?: string
          created_by?: string | null
          direction_id?: string
          id?: string
          industry?: string | null
          name?: string
          notes?: string | null
          source_url?: string | null
          status?: string
          updated_at?: string
          website?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_advertisers_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_applications: {
        Row: {
          account_email: string | null
          application_id: string | null
          audience_countries: string | null
          audience_monthly_size: number | null
          audience_monthly_size_source: string | null
          audience_size_metric: string | null
          audience_verified_at: string | null
          business_description: string | null
          business_location_country: string | null
          business_name: string | null
          business_registration_country: string | null
          business_type: string | null
          business_website: string | null
          created_at: string
          created_by: string | null
          customer_types: string | null
          dashboard_url: string | null
          decision_at: string | null
          decision_reason: string | null
          direction_id: string
          evidence_url: string | null
          id: string
          industries: string | null
          last_checked_at: string | null
          linkedin_url: string | null
          monthly_website_sessions: number | null
          monthly_website_sessions_source: string | null
          network_id: string | null
          next_action: string | null
          next_action_owner: string | null
          next_check_at: string | null
          notes: string | null
          preferred_commission_structure: string | null
          program_id: string | null
          promotion_channels: string | null
          signup_url: string | null
          status: string
          submitted_at: string | null
          tax_residence_country: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          account_email?: string | null
          application_id?: string | null
          audience_countries?: string | null
          audience_monthly_size?: number | null
          audience_monthly_size_source?: string | null
          audience_size_metric?: string | null
          audience_verified_at?: string | null
          business_description?: string | null
          business_location_country?: string | null
          business_name?: string | null
          business_registration_country?: string | null
          business_type?: string | null
          business_website?: string | null
          created_at?: string
          created_by?: string | null
          customer_types?: string | null
          dashboard_url?: string | null
          decision_at?: string | null
          decision_reason?: string | null
          direction_id: string
          evidence_url?: string | null
          id?: string
          industries?: string | null
          last_checked_at?: string | null
          linkedin_url?: string | null
          monthly_website_sessions?: number | null
          monthly_website_sessions_source?: string | null
          network_id?: string | null
          next_action?: string | null
          next_action_owner?: string | null
          next_check_at?: string | null
          notes?: string | null
          preferred_commission_structure?: string | null
          program_id?: string | null
          promotion_channels?: string | null
          signup_url?: string | null
          status?: string
          submitted_at?: string | null
          tax_residence_country?: string | null
          updated_at?: string
        }
        Update: {
          account_email?: string | null
          application_id?: string | null
          audience_countries?: string | null
          audience_monthly_size?: number | null
          audience_monthly_size_source?: string | null
          audience_size_metric?: string | null
          audience_verified_at?: string | null
          business_description?: string | null
          business_location_country?: string | null
          business_name?: string | null
          business_registration_country?: string | null
          business_type?: string | null
          business_website?: string | null
          created_at?: string
          created_by?: string | null
          customer_types?: string | null
          dashboard_url?: string | null
          decision_at?: string | null
          decision_reason?: string | null
          direction_id?: string
          evidence_url?: string | null
          id?: string
          industries?: string | null
          last_checked_at?: string | null
          linkedin_url?: string | null
          monthly_website_sessions?: number | null
          monthly_website_sessions_source?: string | null
          network_id?: string | null
          next_action?: string | null
          next_action_owner?: string | null
          next_check_at?: string | null
          notes?: string | null
          preferred_commission_structure?: string | null
          program_id?: string | null
          promotion_channels?: string | null
          signup_url?: string | null
          status?: string
          submitted_at?: string | null
          tax_residence_country?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_applications_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_applications_network_id_fkey"
            columns: ["network_id"]
            isOneToOne: false
            referencedRelation: "affiliate_networks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_applications_program_id_fkey"
            columns: ["program_id"]
            isOneToOne: false
            referencedRelation: "affiliate_programs"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_campaigns: {
        Row: {
          budget: number
          budget_currency: string
          campaign_code: string | null
          channel: string
          created_at: string
          created_by: string | null
          direction_id: string
          end_date: string | null
          id: string
          landing_url: string | null
          medium: string | null
          name: string
          notes: string | null
          offer_id: string | null
          owner_id: string | null
          source: string | null
          start_date: string | null
          status: string
          tracking_template: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          budget?: number
          budget_currency?: string
          campaign_code?: string | null
          channel: string
          created_at?: string
          created_by?: string | null
          direction_id: string
          end_date?: string | null
          id?: string
          landing_url?: string | null
          medium?: string | null
          name: string
          notes?: string | null
          offer_id?: string | null
          owner_id?: string | null
          source?: string | null
          start_date?: string | null
          status?: string
          tracking_template?: string | null
          updated_at?: string
        }
        Update: {
          budget?: number
          budget_currency?: string
          campaign_code?: string | null
          channel?: string
          created_at?: string
          created_by?: string | null
          direction_id?: string
          end_date?: string | null
          id?: string
          landing_url?: string | null
          medium?: string | null
          name?: string
          notes?: string | null
          offer_id?: string | null
          owner_id?: string | null
          source?: string | null
          start_date?: string | null
          status?: string
          tracking_template?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_campaigns_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_campaigns_offer_id_fkey"
            columns: ["offer_id"]
            isOneToOne: false
            referencedRelation: "affiliate_offers"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_clicks: {
        Row: {
          campaign: string | null
          campaign_id: string | null
          click_ref: string
          clicked_at: string
          content: string | null
          country_code: string | null
          created_at: string
          device_type: string | null
          direction_id: string
          id: string
          is_test: boolean
          landing_path: string | null
          medium: string | null
          offer_id: string | null
          referrer_host: string | null
          source: string | null
          term: string | null
        }
        ComputedFields: never
        Insert: {
          campaign?: string | null
          campaign_id?: string | null
          click_ref: string
          clicked_at?: string
          content?: string | null
          country_code?: string | null
          created_at?: string
          device_type?: string | null
          direction_id: string
          id?: string
          is_test?: boolean
          landing_path?: string | null
          medium?: string | null
          offer_id?: string | null
          referrer_host?: string | null
          source?: string | null
          term?: string | null
        }
        Update: {
          campaign?: string | null
          campaign_id?: string | null
          click_ref?: string
          clicked_at?: string
          content?: string | null
          country_code?: string | null
          created_at?: string
          device_type?: string | null
          direction_id?: string
          id?: string
          is_test?: boolean
          landing_path?: string | null
          medium?: string | null
          offer_id?: string | null
          referrer_host?: string | null
          source?: string | null
          term?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_clicks_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "affiliate_campaigns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_clicks_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_clicks_offer_id_fkey"
            columns: ["offer_id"]
            isOneToOne: false
            referencedRelation: "affiliate_offers"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_commissions: {
        Row: {
          amount: number
          conversion_id: string | null
          created_at: string
          currency: string
          direction_id: string
          expected_payout_at: string | null
          external_ref: string | null
          id: string
          notes: string | null
          offer_id: string | null
          paid_at: string | null
          payout_id: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount?: number
          conversion_id?: string | null
          created_at?: string
          currency?: string
          direction_id: string
          expected_payout_at?: string | null
          external_ref?: string | null
          id?: string
          notes?: string | null
          offer_id?: string | null
          paid_at?: string | null
          payout_id?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          amount?: number
          conversion_id?: string | null
          created_at?: string
          currency?: string
          direction_id?: string
          expected_payout_at?: string | null
          external_ref?: string | null
          id?: string
          notes?: string | null
          offer_id?: string | null
          paid_at?: string | null
          payout_id?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_commissions_conversion_id_fkey"
            columns: ["conversion_id"]
            isOneToOne: false
            referencedRelation: "affiliate_conversions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_commissions_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_commissions_offer_id_fkey"
            columns: ["offer_id"]
            isOneToOne: false
            referencedRelation: "affiliate_offers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_commissions_payout_id_fkey"
            columns: ["payout_id"]
            isOneToOne: false
            referencedRelation: "affiliate_payouts"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_content: {
        Row: {
          audience: string | null
          campaign_id: string | null
          canonical_url: string | null
          channel: string | null
          content_type: string
          created_at: string
          created_by: string | null
          cta: string | null
          direction_id: string
          disclosure_checked: boolean
          disclosure_required: boolean
          id: string
          intent: string | null
          notes: string | null
          offer_id: string | null
          publish_at: string | null
          published_at: string | null
          status: string
          target_keyword: string | null
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          audience?: string | null
          campaign_id?: string | null
          canonical_url?: string | null
          channel?: string | null
          content_type?: string
          created_at?: string
          created_by?: string | null
          cta?: string | null
          direction_id: string
          disclosure_checked?: boolean
          disclosure_required?: boolean
          id?: string
          intent?: string | null
          notes?: string | null
          offer_id?: string | null
          publish_at?: string | null
          published_at?: string | null
          status?: string
          target_keyword?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          audience?: string | null
          campaign_id?: string | null
          canonical_url?: string | null
          channel?: string | null
          content_type?: string
          created_at?: string
          created_by?: string | null
          cta?: string | null
          direction_id?: string
          disclosure_checked?: boolean
          disclosure_required?: boolean
          id?: string
          intent?: string | null
          notes?: string | null
          offer_id?: string | null
          publish_at?: string | null
          published_at?: string | null
          status?: string
          target_keyword?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_content_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "affiliate_campaigns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_content_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_content_offer_id_fkey"
            columns: ["offer_id"]
            isOneToOne: false
            referencedRelation: "affiliate_offers"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_conversions: {
        Row: {
          amount: number | null
          campaign_id: string | null
          click_id: string | null
          conversion_type: string
          created_at: string
          currency: string | null
          direction_id: string
          external_conversion_id: string | null
          id: string
          notes: string | null
          occurred_at: string
          offer_id: string | null
          source: string | null
          status: string
        }
        ComputedFields: never
        Insert: {
          amount?: number | null
          campaign_id?: string | null
          click_id?: string | null
          conversion_type?: string
          created_at?: string
          currency?: string | null
          direction_id: string
          external_conversion_id?: string | null
          id?: string
          notes?: string | null
          occurred_at?: string
          offer_id?: string | null
          source?: string | null
          status?: string
        }
        Update: {
          amount?: number | null
          campaign_id?: string | null
          click_id?: string | null
          conversion_type?: string
          created_at?: string
          currency?: string | null
          direction_id?: string
          external_conversion_id?: string | null
          id?: string
          notes?: string | null
          occurred_at?: string
          offer_id?: string | null
          source?: string | null
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_conversions_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "affiliate_campaigns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_conversions_click_id_fkey"
            columns: ["click_id"]
            isOneToOne: false
            referencedRelation: "affiliate_clicks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_conversions_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_conversions_offer_id_fkey"
            columns: ["offer_id"]
            isOneToOne: false
            referencedRelation: "affiliate_offers"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_expenses: {
        Row: {
          amount: number
          campaign_id: string | null
          created_at: string
          created_by: string | null
          currency: string
          description: string | null
          direction_id: string
          expense_type: string
          id: string
          occurred_on: string
          status: string
        }
        ComputedFields: never
        Insert: {
          amount: number
          campaign_id?: string | null
          created_at?: string
          created_by?: string | null
          currency?: string
          description?: string | null
          direction_id: string
          expense_type: string
          id?: string
          occurred_on?: string
          status?: string
        }
        Update: {
          amount?: number
          campaign_id?: string | null
          created_at?: string
          created_by?: string | null
          currency?: string
          description?: string | null
          direction_id?: string
          expense_type?: string
          id?: string
          occurred_on?: string
          status?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_expenses_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "affiliate_campaigns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_expenses_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_networks: {
        Row: {
          contact_email: string | null
          contact_name: string | null
          created_at: string
          created_by: string | null
          direction_id: string
          geo_supported: string[]
          id: string
          name: string
          notes: string | null
          payment_terms: string | null
          payout_currency: string
          payout_threshold: number | null
          source_url: string | null
          status: string
          updated_at: string
          website: string | null
        }
        ComputedFields: never
        Insert: {
          contact_email?: string | null
          contact_name?: string | null
          created_at?: string
          created_by?: string | null
          direction_id: string
          geo_supported?: string[]
          id?: string
          name: string
          notes?: string | null
          payment_terms?: string | null
          payout_currency?: string
          payout_threshold?: number | null
          source_url?: string | null
          status?: string
          updated_at?: string
          website?: string | null
        }
        Update: {
          contact_email?: string | null
          contact_name?: string | null
          created_at?: string
          created_by?: string | null
          direction_id?: string
          geo_supported?: string[]
          id?: string
          name?: string
          notes?: string | null
          payment_terms?: string | null
          payout_currency?: string
          payout_threshold?: number | null
          source_url?: string | null
          status?: string
          updated_at?: string
          website?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_networks_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_offers: {
        Row: {
          affiliate_url: string | null
          audience: string | null
          category: string | null
          channel_fit_score: number | null
          commission_currency: string | null
          commission_score: number | null
          commission_type: string
          commission_value: number | null
          competition_score: number | null
          conversion_score: number | null
          cookie_days: number | null
          created_at: string
          created_by: string | null
          demand_score: number | null
          direction_id: string
          geo_score: number | null
          geo_supported: string[]
          id: string
          landing_url: string | null
          ltv_score: number | null
          name: string
          notes: string | null
          payout_score: number | null
          program_id: string | null
          quality_score: number | null
          score_evidence: string | null
          score_total: number | null
          source_url: string | null
          status: string
          updated_at: string
          verified_at: string | null
        }
        ComputedFields: never
        Insert: {
          affiliate_url?: string | null
          audience?: string | null
          category?: string | null
          channel_fit_score?: number | null
          commission_currency?: string | null
          commission_score?: number | null
          commission_type?: string
          commission_value?: number | null
          competition_score?: number | null
          conversion_score?: number | null
          cookie_days?: number | null
          created_at?: string
          created_by?: string | null
          demand_score?: number | null
          direction_id: string
          geo_score?: number | null
          geo_supported?: string[]
          id?: string
          landing_url?: string | null
          ltv_score?: number | null
          name: string
          notes?: string | null
          payout_score?: number | null
          program_id?: string | null
          quality_score?: number | null
          score_evidence?: string | null
          score_total?: never
          source_url?: string | null
          status?: string
          updated_at?: string
          verified_at?: string | null
        }
        Update: {
          affiliate_url?: string | null
          audience?: string | null
          category?: string | null
          channel_fit_score?: number | null
          commission_currency?: string | null
          commission_score?: number | null
          commission_type?: string
          commission_value?: number | null
          competition_score?: number | null
          conversion_score?: number | null
          cookie_days?: number | null
          created_at?: string
          created_by?: string | null
          demand_score?: number | null
          direction_id?: string
          geo_score?: number | null
          geo_supported?: string[]
          id?: string
          landing_url?: string | null
          ltv_score?: number | null
          name?: string
          notes?: string | null
          payout_score?: number | null
          program_id?: string | null
          quality_score?: number | null
          score_evidence?: string | null
          score_total?: never
          source_url?: string | null
          status?: string
          updated_at?: string
          verified_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_offers_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_offers_program_id_fkey"
            columns: ["program_id"]
            isOneToOne: false
            referencedRelation: "affiliate_programs"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_payout_routes: {
        Row: {
          checked_at: string | null
          created_at: string
          currencies: string[]
          direction_id: string
          eligibility_status: string
          fee_summary: string | null
          id: string
          network_name: string
          payout_method: string
          program_name: string | null
          restrictions: string | null
          source_url: string | null
          supported_bank_countries: string[]
          tax_residency_scope: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          checked_at?: string | null
          created_at?: string
          currencies?: string[]
          direction_id: string
          eligibility_status?: string
          fee_summary?: string | null
          id?: string
          network_name: string
          payout_method: string
          program_name?: string | null
          restrictions?: string | null
          source_url?: string | null
          supported_bank_countries?: string[]
          tax_residency_scope?: string | null
          updated_at?: string
        }
        Update: {
          checked_at?: string | null
          created_at?: string
          currencies?: string[]
          direction_id?: string
          eligibility_status?: string
          fee_summary?: string | null
          id?: string
          network_name?: string
          payout_method?: string
          program_name?: string | null
          restrictions?: string | null
          source_url?: string | null
          supported_bank_countries?: string[]
          tax_residency_scope?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_payout_routes_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_payouts: {
        Row: {
          amount: number
          created_at: string
          created_by: string | null
          currency: string
          direction_id: string
          id: string
          network_id: string | null
          notes: string | null
          paid_at: string | null
          payment_method: string | null
          payout_reference: string | null
          requested_at: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          amount?: number
          created_at?: string
          created_by?: string | null
          currency?: string
          direction_id: string
          id?: string
          network_id?: string | null
          notes?: string | null
          paid_at?: string | null
          payment_method?: string | null
          payout_reference?: string | null
          requested_at?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          amount?: number
          created_at?: string
          created_by?: string | null
          currency?: string
          direction_id?: string
          id?: string
          network_id?: string | null
          notes?: string | null
          paid_at?: string | null
          payment_method?: string | null
          payout_reference?: string | null
          requested_at?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_payouts_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_payouts_network_id_fkey"
            columns: ["network_id"]
            isOneToOne: false
            referencedRelation: "affiliate_networks"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_programs: {
        Row: {
          advertiser_id: string | null
          advertiser_name: string
          attribution_model: string | null
          commission_currency: string | null
          commission_type: string
          commission_value: number | null
          cookie_days: number | null
          created_at: string
          created_by: string | null
          direction_id: string
          evidence_notes: string | null
          geo_supported: string[]
          id: string
          network_id: string | null
          payout_terms: string | null
          program_name: string
          restrictions: string | null
          source_url: string | null
          status: string
          updated_at: string
          verified_at: string | null
          website: string | null
        }
        ComputedFields: never
        Insert: {
          advertiser_id?: string | null
          advertiser_name: string
          attribution_model?: string | null
          commission_currency?: string | null
          commission_type?: string
          commission_value?: number | null
          cookie_days?: number | null
          created_at?: string
          created_by?: string | null
          direction_id: string
          evidence_notes?: string | null
          geo_supported?: string[]
          id?: string
          network_id?: string | null
          payout_terms?: string | null
          program_name: string
          restrictions?: string | null
          source_url?: string | null
          status?: string
          updated_at?: string
          verified_at?: string | null
          website?: string | null
        }
        Update: {
          advertiser_id?: string | null
          advertiser_name?: string
          attribution_model?: string | null
          commission_currency?: string | null
          commission_type?: string
          commission_value?: number | null
          cookie_days?: number | null
          created_at?: string
          created_by?: string | null
          direction_id?: string
          evidence_notes?: string | null
          geo_supported?: string[]
          id?: string
          network_id?: string | null
          payout_terms?: string | null
          program_name?: string
          restrictions?: string | null
          source_url?: string | null
          status?: string
          updated_at?: string
          verified_at?: string | null
          website?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_programs_advertiser_id_fkey"
            columns: ["advertiser_id"]
            isOneToOne: false
            referencedRelation: "affiliate_advertisers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_programs_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_programs_network_id_fkey"
            columns: ["network_id"]
            isOneToOne: false
            referencedRelation: "affiliate_networks"
            referencedColumns: ["id"]
          },
        ]
      }
      affiliate_tracking_links: {
        Row: {
          campaign: string | null
          campaign_id: string | null
          channel: string | null
          click_id_parameter: string | null
          content: string | null
          created_at: string
          created_by: string | null
          destination_url: string
          direction_id: string
          id: string
          label: string
          medium: string | null
          notes: string | null
          offer_id: string | null
          source: string | null
          status: string
          term: string | null
          tracking_id: string
          tracking_url: string | null
          updated_at: string
          verified_at: string | null
        }
        ComputedFields: never
        Insert: {
          campaign?: string | null
          campaign_id?: string | null
          channel?: string | null
          click_id_parameter?: string | null
          content?: string | null
          created_at?: string
          created_by?: string | null
          destination_url: string
          direction_id: string
          id?: string
          label: string
          medium?: string | null
          notes?: string | null
          offer_id?: string | null
          source?: string | null
          status?: string
          term?: string | null
          tracking_id: string
          tracking_url?: string | null
          updated_at?: string
          verified_at?: string | null
        }
        Update: {
          campaign?: string | null
          campaign_id?: string | null
          channel?: string | null
          click_id_parameter?: string | null
          content?: string | null
          created_at?: string
          created_by?: string | null
          destination_url?: string
          direction_id?: string
          id?: string
          label?: string
          medium?: string | null
          notes?: string | null
          offer_id?: string | null
          source?: string | null
          status?: string
          term?: string | null
          tracking_id?: string
          tracking_url?: string | null
          updated_at?: string
          verified_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "affiliate_tracking_links_campaign_id_fkey"
            columns: ["campaign_id"]
            isOneToOne: false
            referencedRelation: "affiliate_campaigns"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_tracking_links_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "affiliate_tracking_links_offer_id_fkey"
            columns: ["offer_id"]
            isOneToOne: false
            referencedRelation: "affiliate_offers"
            referencedColumns: ["id"]
          },
        ]
      }
      audit_log: {
        Row: {
          action: string
          actor_id: string | null
          changed_at: string
          direction_id: string | null
          entity_id: string | null
          entity_table: string
          id: number
          metadata: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          changed_at?: string
          direction_id?: string | null
          entity_id?: string | null
          entity_table: string
          id?: never
          metadata?: NonNullable<Json>
        }
        Update: {
          action?: string
          actor_id?: string | null
          changed_at?: string
          direction_id?: string | null
          entity_id?: string | null
          entity_table?: string
          id?: never
          metadata?: NonNullable<Json>
        }
        Relationships: [
          {
            foreignKeyName: "audit_log_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      contacts: {
        Row: {
          account_id: string | null
          created_at: string
          created_by: string | null
          email: string | null
          full_name: string
          id: string
          job_title: string | null
          notes: string | null
          phone: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          account_id?: string | null
          created_at?: string
          created_by?: string | null
          email?: string | null
          full_name: string
          id?: string
          job_title?: string | null
          notes?: string | null
          phone?: string | null
          updated_at?: string
        }
        Update: {
          account_id?: string | null
          created_at?: string
          created_by?: string | null
          email?: string | null
          full_name?: string
          id?: string
          job_title?: string | null
          notes?: string | null
          phone?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "contacts_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "accounts"
            referencedColumns: ["id"]
          },
        ]
      }
      delivery_projects: {
        Row: {
          account_id: string
          created_at: string
          direction_id: string
          end_date: string | null
          id: string
          name: string
          notes: string | null
          offer_id: string | null
          opportunity_id: string | null
          owner_id: string | null
          start_date: string | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          account_id: string
          created_at?: string
          direction_id: string
          end_date?: string | null
          id?: string
          name: string
          notes?: string | null
          offer_id?: string | null
          opportunity_id?: string | null
          owner_id?: string | null
          start_date?: string | null
          status?: string
          updated_at?: string
        }
        Update: {
          account_id?: string
          created_at?: string
          direction_id?: string
          end_date?: string | null
          id?: string
          name?: string
          notes?: string | null
          offer_id?: string | null
          opportunity_id?: string | null
          owner_id?: string | null
          start_date?: string | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "delivery_projects_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "delivery_projects_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "delivery_projects_offer_id_fkey"
            columns: ["offer_id"]
            isOneToOne: false
            referencedRelation: "offers"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "delivery_projects_opportunity_id_fkey"
            columns: ["opportunity_id"]
            isOneToOne: false
            referencedRelation: "opportunities"
            referencedColumns: ["id"]
          },
        ]
      }
      directions: {
        Row: {
          code: string
          created_at: string
          description: string | null
          id: string
          is_active: boolean
          name: string
          sort_order: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          description?: string | null
          id?: string
          is_active?: boolean
          name: string
          sort_order?: number
          updated_at?: string
        }
        Update: {
          code?: string
          created_at?: string
          description?: string | null
          id?: string
          is_active?: boolean
          name?: string
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      leads: {
        Row: {
          account_id: string | null
          contact_id: string | null
          created_at: string
          direction_id: string
          id: string
          notes: string | null
          owner_id: string | null
          score: number | null
          source: string | null
          status: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          account_id?: string | null
          contact_id?: string | null
          created_at?: string
          direction_id: string
          id?: string
          notes?: string | null
          owner_id?: string | null
          score?: number | null
          source?: string | null
          status?: string
          title: string
          updated_at?: string
        }
        Update: {
          account_id?: string | null
          contact_id?: string | null
          created_at?: string
          direction_id?: string
          id?: string
          notes?: string | null
          owner_id?: string | null
          score?: number | null
          source?: string | null
          status?: string
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "leads_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_contact_id_fkey"
            columns: ["contact_id"]
            isOneToOne: false
            referencedRelation: "contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leads_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      offers: {
        Row: {
          billing_model: string
          created_at: string
          currency: string
          description: string | null
          direction_id: string
          id: string
          is_active: boolean
          name: string
          price: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          billing_model?: string
          created_at?: string
          currency?: string
          description?: string | null
          direction_id: string
          id?: string
          is_active?: boolean
          name: string
          price?: number
          updated_at?: string
        }
        Update: {
          billing_model?: string
          created_at?: string
          currency?: string
          description?: string | null
          direction_id?: string
          id?: string
          is_active?: boolean
          name?: string
          price?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "offers_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      opportunities: {
        Row: {
          account_id: string
          amount: number
          contact_id: string | null
          created_at: string
          currency: string
          direction_id: string
          expected_close_date: string | null
          id: string
          notes: string | null
          owner_id: string | null
          probability: number
          stage: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          account_id: string
          amount?: number
          contact_id?: string | null
          created_at?: string
          currency?: string
          direction_id: string
          expected_close_date?: string | null
          id?: string
          notes?: string | null
          owner_id?: string | null
          probability?: number
          stage?: string
          title: string
          updated_at?: string
        }
        Update: {
          account_id?: string
          amount?: number
          contact_id?: string | null
          created_at?: string
          currency?: string
          direction_id?: string
          expected_close_date?: string | null
          id?: string
          notes?: string | null
          owner_id?: string | null
          probability?: number
          stage?: string
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "opportunities_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "opportunities_contact_id_fkey"
            columns: ["contact_id"]
            isOneToOne: false
            referencedRelation: "contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "opportunities_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          avatar_url: string | null
          created_at: string
          full_name: string | null
          id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          avatar_url?: string | null
          created_at?: string
          full_name?: string | null
          id: string
          updated_at?: string
        }
        Update: {
          avatar_url?: string | null
          created_at?: string
          full_name?: string | null
          id?: string
          updated_at?: string
        }
        Relationships: []
      }
      tasks: {
        Row: {
          account_id: string | null
          assigned_to: string | null
          created_at: string
          created_by: string | null
          description: string | null
          direction_id: string
          due_at: string | null
          id: string
          opportunity_id: string | null
          priority: string
          status: string
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          account_id?: string | null
          assigned_to?: string | null
          created_at?: string
          created_by?: string | null
          description?: string | null
          direction_id: string
          due_at?: string | null
          id?: string
          opportunity_id?: string | null
          priority?: string
          status?: string
          title: string
          updated_at?: string
        }
        Update: {
          account_id?: string | null
          assigned_to?: string | null
          created_at?: string
          created_by?: string | null
          description?: string | null
          direction_id?: string
          due_at?: string | null
          id?: string
          opportunity_id?: string | null
          priority?: string
          status?: string
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "tasks_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tasks_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "tasks_opportunity_id_fkey"
            columns: ["opportunity_id"]
            isOneToOne: false
            referencedRelation: "opportunities"
            referencedColumns: ["id"]
          },
        ]
      }
      touchpoints: {
        Row: {
          account_id: string | null
          campaign: string | null
          channel: string
          contact_id: string | null
          created_at: string
          direction_id: string
          external_ref: string | null
          id: string
          occurred_at: string
          source: string | null
        }
        ComputedFields: never
        Insert: {
          account_id?: string | null
          campaign?: string | null
          channel: string
          contact_id?: string | null
          created_at?: string
          direction_id: string
          external_ref?: string | null
          id?: string
          occurred_at?: string
          source?: string | null
        }
        Update: {
          account_id?: string | null
          campaign?: string | null
          channel?: string
          contact_id?: string | null
          created_at?: string
          direction_id?: string
          external_ref?: string | null
          id?: string
          occurred_at?: string
          source?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "touchpoints_account_id_fkey"
            columns: ["account_id"]
            isOneToOne: false
            referencedRelation: "accounts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "touchpoints_contact_id_fkey"
            columns: ["contact_id"]
            isOneToOne: false
            referencedRelation: "contacts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "touchpoints_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
        ]
      }
      user_affiliate_payout_profiles: {
        Row: {
          created_at: string
          direction_id: string
          eligibility_status: string
          fee_summary: string | null
          id: string
          instrument_id: string | null
          instrument_label: string | null
          is_primary: boolean
          last_checked_at: string | null
          minimum_threshold: number | null
          network_id: string | null
          notes: string | null
          partner_name: string
          payout_currency: string | null
          payout_method: string | null
          program_id: string | null
          provider_confirmation_date: string | null
          source_url: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          direction_id: string
          eligibility_status?: string
          fee_summary?: string | null
          id?: string
          instrument_id?: string | null
          instrument_label?: string | null
          is_primary?: boolean
          last_checked_at?: string | null
          minimum_threshold?: number | null
          network_id?: string | null
          notes?: string | null
          partner_name: string
          payout_currency?: string | null
          payout_method?: string | null
          program_id?: string | null
          provider_confirmation_date?: string | null
          source_url?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          direction_id?: string
          eligibility_status?: string
          fee_summary?: string | null
          id?: string
          instrument_id?: string | null
          instrument_label?: string | null
          is_primary?: boolean
          last_checked_at?: string | null
          minimum_threshold?: number | null
          network_id?: string | null
          notes?: string | null
          partner_name?: string
          payout_currency?: string | null
          payout_method?: string | null
          program_id?: string | null
          provider_confirmation_date?: string | null
          source_url?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_affiliate_payout_profiles_direction_id_fkey"
            columns: ["direction_id"]
            isOneToOne: false
            referencedRelation: "directions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_affiliate_payout_profiles_instrument_id_fkey"
            columns: ["instrument_id"]
            isOneToOne: false
            referencedRelation: "user_financial_instruments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_affiliate_payout_profiles_network_id_fkey"
            columns: ["network_id"]
            isOneToOne: false
            referencedRelation: "affiliate_networks"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_affiliate_payout_profiles_program_id_fkey"
            columns: ["program_id"]
            isOneToOne: false
            referencedRelation: "affiliate_programs"
            referencedColumns: ["id"]
          },
        ]
      }
      user_financial_instruments: {
        Row: {
          account_holder_matches: boolean | null
          country: string
          created_at: string
          currency: string | null
          evidence_reference: string | null
          id: string
          institution: string
          instrument_type: string
          is_active: boolean
          notes: string | null
          payout_rails: string[]
          profile_id: string
          receives_international: boolean | null
          updated_at: string
          user_id: string
          verification_status: string
          verified_at: string | null
        }
        ComputedFields: never
        Insert: {
          account_holder_matches?: boolean | null
          country: string
          created_at?: string
          currency?: string | null
          evidence_reference?: string | null
          id?: string
          institution: string
          instrument_type: string
          is_active?: boolean
          notes?: string | null
          payout_rails?: string[]
          profile_id: string
          receives_international?: boolean | null
          updated_at?: string
          user_id: string
          verification_status?: string
          verified_at?: string | null
        }
        Update: {
          account_holder_matches?: boolean | null
          country?: string
          created_at?: string
          currency?: string | null
          evidence_reference?: string | null
          id?: string
          institution?: string
          instrument_type?: string
          is_active?: boolean
          notes?: string | null
          payout_rails?: string[]
          profile_id?: string
          receives_international?: boolean | null
          updated_at?: string
          user_id?: string
          verification_status?: string
          verified_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "user_financial_instruments_profile_id_fkey"
            columns: ["profile_id"]
            isOneToOne: false
            referencedRelation: "user_financial_profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      user_financial_profiles: {
        Row: {
          audience_countries: string[]
          business_type: string | null
          created_at: string
          id: string
          legal_name: string | null
          legal_registration_country: string | null
          operating_country: string | null
          profile_notes: string | null
          residency_days_current_year: number | null
          tax_profile_status: string
          tax_profile_verified_at: string | null
          tax_residence_basis: string | null
          tax_residence_country: string
          updated_at: string
          user_id: string
          website: string | null
        }
        ComputedFields: never
        Insert: {
          audience_countries?: string[]
          business_type?: string | null
          created_at?: string
          id?: string
          legal_name?: string | null
          legal_registration_country?: string | null
          operating_country?: string | null
          profile_notes?: string | null
          residency_days_current_year?: number | null
          tax_profile_status?: string
          tax_profile_verified_at?: string | null
          tax_residence_basis?: string | null
          tax_residence_country?: string
          updated_at?: string
          user_id: string
          website?: string | null
        }
        Update: {
          audience_countries?: string[]
          business_type?: string | null
          created_at?: string
          id?: string
          legal_name?: string | null
          legal_registration_country?: string | null
          operating_country?: string | null
          profile_notes?: string | null
          residency_days_current_year?: number | null
          tax_profile_status?: string
          tax_profile_verified_at?: string | null
          tax_residence_basis?: string | null
          tax_residence_country?: string
          updated_at?: string
          user_id?: string
          website?: string | null
        }
        Relationships: []
      }
      user_tax_scenarios: {
        Row: {
          country: string
          created_at: string
          estimated_effective_rate: number | null
          expected_days_per_year: number | null
          foreign_income_treatment: string | null
          id: string
          legal_basis: string | null
          notes: string | null
          professional_reviewed: boolean
          source_url: string | null
          status: string
          tax_regime: string | null
          treaty_and_reporting_notes: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          country: string
          created_at?: string
          estimated_effective_rate?: number | null
          expected_days_per_year?: number | null
          foreign_income_treatment?: string | null
          id?: string
          legal_basis?: string | null
          notes?: string | null
          professional_reviewed?: boolean
          source_url?: string | null
          status?: string
          tax_regime?: string | null
          treaty_and_reporting_notes?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          country?: string
          created_at?: string
          estimated_effective_rate?: number | null
          expected_days_per_year?: number | null
          foreign_income_treatment?: string | null
          id?: string
          legal_basis?: string | null
          notes?: string | null
          professional_reviewed?: boolean
          source_url?: string | null
          status?: string
          tax_regime?: string | null
          treaty_and_reporting_notes?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: []
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      [_ in never]: never
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {},
  },
} as const
