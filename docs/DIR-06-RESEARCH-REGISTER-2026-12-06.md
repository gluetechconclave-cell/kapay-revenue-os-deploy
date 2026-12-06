# DIR-06 — Реестр исследования 30 партнёрских программ
Дата контрольного среза: 2026-12-06
Источник истины: Supabase `public.affiliate_programs` и `public.affiliate_offers`.
Статус всех записей: `research`. Ни одна программа не считается одобренной или активной.

## Правила оценки
Следуем DIR-06 Master Prompt: score 0–100 выставляется только при наличии доказательств по всем критериям. Неизвестные значения не заменяются предположениями. В текущем срезе для 30 карточек score-компоненты очищены от прежних экспертных догадок; generated `score_total=0` в БД означает технический ноль при пустых компонентах, а не рейтинг 0/100. В интерфейсе такой случай нужно отображать как «Не оценено».
Критерии: спрос 20; комиссия 15; конверсионный потенциал 15; качество продукта/рекламодателя 15; география 10; LTV 10; выплаты 5; конкуренция 5; соответствие каналам 5.
Нулевой geo-score нельзя трактовать как запрет: это отсутствие доказательства допуска в конкретной стране.

## Реестр 30 кандидатов

| # | Программа | Модель/состояние исследования | Официальный источник | Основной пробел / следующий шаг |
|---:|---|---|---|---|
| 1 | Apollo.io | Direct affiliate; 15% monthly / 20% annual revenue first year; 90-day attribution (FACT) | https://www.apollo.io/terms/affiliate-partner-program | Проверить payout provider, tax residence, eligible geos, final dashboard terms |
| 2 | beehiiv | Direct partner; public tiers up to 60% recurring 12 months (FACT, rate tier varies) | https://www.beehiiv.com/partners | Verify exact tier, payout rail (Dub/Stripe Express), geo, restrictions |
| 3 | Chatbase | Affiliate; commission rate dashboard-only; 12-month earning window, 90-day referral window, $100 threshold (FACT) | https://www.chatbase.co/affiliates/terms | Confirm rate in dashboard, country payout support and tax flow |
| 4 | ClickUp | Affiliate; 30-day cookie, last paid marketing touch, payout lock schedule (FACT) | https://clickup.com/partners/affiliates | Confirm commission amount and commissionable countries |
| 5 | Close CRM | Affiliate Partner; 30% subscription revenue up to 12 months for post-2025-02-01 referrals (FACT) | https://close.com/partners/partner-program-agreement | Confirm PartnerStack offer, payout and country eligibility |
| 6 | CustomGPT.ai | Research candidate; terms not verified | https://www.afflemi.com/affiliate-programs/saas | Find official program page/terms; do not rely on directory claims |
| 7 | Deel | Affiliate; up to $500 qualified sales referral + $1,000 new paying customer (FACT, distinct events) | https://www.deel.com/partner/affiliates/ | Confirm eligibility, attribution, payout and countries |
| 8 | ElevenLabs | Affiliate; official tiers 22% on Starter/Creator/Pro/Scale and 11% Business for first 12 months (FACT) | https://elevenlabs.io/affiliates-terms | Confirm payout route and individual eligibility for operator’s tax residence |
| 9 | FreshBooks | Affiliate via PartnerStack; up to $200 per paid subscriber and trial events (FACT) | https://www.freshbooks.com/affiliate-program | Exact commission matrix, payout terms and geography in dashboard |
| 10 | Freshworks | Official Affiliate Partner agreement located (FACT); commission not captured | https://www.freshworks.com/company/affiliate-partner/terms-and-conditions/ | Extract rate, validation, payout and country terms from agreement/dashboard |
| 11 | GoHighLevel | Affiliate; 40% direct recurring, 5% second tier by approval; 90-day last click (FACT) | https://www.gohighlevel.com/affiliate-policy | Review full legal agreement, payout provider/country and forfeiture/clawback |
| 12 | GummySearch | Research candidate; current official program not verified | https://www.afflemi.com/affiliate-programs/saas | Verify product/program still active and official terms; otherwise reject |
| 13 | HubSpot | Affiliate via Impact; 30% recurring up to 1 year; 180-day cookie (FACT) | https://www.hubspot.com/partners/affiliates | Verify country/tax/payout and approval requirements |
| 14 | Lovable | Affiliate landing page advertises up to $100 per first-time subscriber (FACT); separate partner-service track exists | https://lovable.dev/partners/affiliates | Confirm which affiliate track is open, exact qualifying event, payout/geography |
| 15 | Make | Affiliate; 35% subscription payments for 12 months; 30-day cookie; $100 threshold and 3 unique paying users; Wise (FACT) | https://www.make.com/affiliate | Verify Wise receiving capability for operator’s actual payout country |
| 16 | monday.com | Official Authorized Partner program found, not verified as generic publisher affiliate (FACT) | https://partners.monday.com/authorized-partners/program-information/ | Reclassify as service/channel partner or remove from affiliate shortlist |
| 17 | Pabbly Connect | Affiliate; 30% recurring subscriptions; 20% lifetime deals; 365-day cookie; $50 threshold, 60-day hold, PayPal-focused payout (FACT) | https://buy.pabbly.com/terms-conditions/affiliate-program-terms-conditions/ | Confirm country payout support and invoice/tax rules |
| 18 | Pipedrive | Affiliate; 20% first-year revenue share baseline, growth tier up to 30%; 90-day cookie (FACT) | https://www.pipedrive.com/en/affiliate-partnership | Verify PartnerStack payout rail and audience-country eligibility |
| 19 | Salesflare | Official terms: 30% lifetime subscription fees; PartnerStack payout (FACT) | https://howto.salesflare.com/en/articles/6970511-partner-program-terms | Confirm current offer in PartnerStack and payout country |
| 20 | SavvyCal | Research candidate; public secondary listing only | https://www.afflemi.com/affiliate-programs/saas | Locate official Rewardful registration/terms and payout details |
| 21 | Scribe | Research candidate; public secondary listing only | https://www.afflemi.com/affiliate-programs/saas | Locate official affiliate terms and current availability |
| 22 | Skool | Official help: 40% of qualifying subscription; 14-day last-touch and pending period (FACT) | https://help.skool.com/article/33-how-to-refer-others-to-skool | Verify current plan eligibility, payout country/KYC and tax requirements |
| 23 | Squarespace | Official help: $100–$200 for first-time website/Acuity subscriptions; selective approval (FACT) | https://support.squarespace.com/hc/en-us/articles/4424080134413-Squarespace-Affiliate-Program-vs-Squarespace-Circle-referral-payments | Confirm current master terms, cookie, payout and country |
| 24 | Teamwork.com | Official page confirms solution/integration partner tracks; standalone affiliate program not confirmed | https://www.teamwork.com/partners/ | Reclassify or remove from affiliate program list |
| 25 | Time Doctor | PartnerStack directory says affiliate program paid monthly; 2025 agreement has potentially conflicting active-customer condition | https://www.timedoctor.com/partner | Obtain current in-dashboard terms and commission schedule |
| 26 | Unicorn Platform | Official terms: 30-day cookie, monthly payout; public rate not specified (FACT) | https://unicornplatform.com/affiliate-program-terms/ | Confirm commission rate and payout rail; paid media prohibited |
| 27 | Wix | Official affiliate program exists; new Premium subscriber conversion, global promotion statement; rate varies (FACT) | https://www.wix.com/about/affiliates | Confirm commission matrix, payout methods, country and attribution |
| 28 | Wrike | Research candidate; public secondary listing only | https://www.afflemi.com/affiliate-programs/saas | Locate official program and current terms; verify availability |
| 29 | Xero | Official site confirms affiliate program for publishers/influencers/content creators (FACT) | https://www.xero.com/id/partnerships/ | Commission, attribution, payout and eligible regions not captured |
| 30 | Zoho | Official affiliate: 15% of qualified sales for 12 months, 90-day cookie, 60-day stickiness; higher tiers to 20% (FACT) | https://www.zoho.com/affiliate/ | Confirm payout rail/country and program approval |

## Исследовательский вывод
- 30 карточек-кандидатов заведены в CRM; это не 30 подтверждённых и доступных программ.
- 25 карточек имеют проверенную ссылку на официальный источник; однако наличие официальной страницы не всегда подтверждает отдельную открытую affiliate-программу; по остальным требуется дополнительная проверка, а часть кандидатов может быть переклассифицирована или исключена.
- Ни один финальный рейтинг 0–100 не выставлен: спрос, фактическая конверсия, география налоговой резиденции, payout rail, конкуренция и соответствие фактическим каналам KAPAY ещё не подтверждены в достаточном объёме.
- Предварительная очередь углублённой проверки: HubSpot, Make, ElevenLabs, beehiiv, Pipedrive, Zoho, Apollo, Close, GoHighLevel, Chatbase. Это очередь исследования, не финальный топ-5 и не рекомендация к регистрации до проверки географии/выплат.

## Регистрации
Канонический реестр — Supabase `public.affiliate_applications`. На дату среза: PartnerStack = `owner_action_required`; Awin = `not_started`; impact.com = `not_started`. Заявки не отправлены. Создание аккаунта, KYC, принятие условий и ввод платёжных/налоговых данных остаются действиями владельца.

## Следующие шаги
1. Получить подтверждённую страну налоговой резиденции и географию целевой аудитории.
2. Проверить payout rail для этой страны по каждому из 10 приоритетных кандидатов.
3. Уточнить каналы и активы продвижения KAPAY; сопоставить с запретами офферов.
4. После появления доказательств — заполнить score-компоненты, выбрать пять лучших и только затем подготовить заявки.
5. Не создавать tracking links до approval и выдачи персональных affiliate URLs.
