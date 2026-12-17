# ACAT — TradingView Pine Evidence v1

**Статус:** Draft / offline contract verified; TradingView receiver not connected.  
**Репозиторий:** gluetechconclave-cell/kapay-revenue-os-deploy  
**PR:** [#156](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/pull/156)  
**AGI competency contract:** docs/ACAT-TRADINGVIEW-AGI-COMPETENCY.md

## Назначение

Pine Script v6 используется как независимый вспомогательный источник для проверки рыночных данных ACAT. Он сопоставляет OHLC и время закрытия бара графика с выбранным инструментом другой биржи на том же таймфрейме. Это дополнительное доказательство, а не источник истины и не торговый сигнал.

## Что проверяется

- наличие данных обеих сторон;
- корректность OHLC-структуры;
- совпадение времени открытия и закрытия бара;
- различие биржевых префиксов (практический proxy, но не доказательство независимого владельца или независимого market-data feed);
- совпадение тикера инструмента;
- максимальное отклонение OHLC в basis points относительно close основного источника.

Объём передаётся как исходное значение, но не сравнивается: биржи могут использовать разные единицы и правила агрегации.

## Безопасность и временная модель

- Используется предыдущий завершённый бар обеих сторон ([1]) с barmerge.gaps_on и barmerge.lookahead_on.
- Событие отправляется только после подтверждения текущего realtime-бара графика. Это даёт намеренную задержку на один бар, но не использует формирующийся бар второго источника.
- JSON alerts are disabled by default. Pine не содержит webhook URL, API key, token, HMAC secret или торговых функций.
- Событие маркируется untrusted_external_feed, source_authentication=not_verified в серверном отчёте и execution_authority=false.
- Pine alerts — только forward-only канал; исторический backfill через них не выполняется.
- Никакие ордера, позиции, балансы, ключи или production database не затрагиваются.

## Статусы

| Статус | Значение |
|---|---|
| within_tolerance | Данные пригодны как дополнительное подтверждение |
| price_divergence | Отклонение выше заданного порога; hold |
| timestamp_mismatch | Временные границы баров различаются; hold |
| reference_missing | Нет данных второго источника; hold |
| reference_ohlc_invalid / primary_ohlc_invalid | Некорректная OHLC-структура; quarantine |
| sources_not_independent | Оба источника принадлежат одной бирже; hold |
| symbol_mismatch | Сравниваются разные инструменты; hold |

Значение 15 bps по умолчанию — стартовый параметр, а не универсальная граница качества. Его нужно калибровать по инструменту, таймфрейму, типу рынка и реальному распределению расхождений.

## Ручная проверка в TradingView

1. Откройте Pine Editor в TradingView и вставьте файл integrations/tradingview/acat_market_data_integrity_v1.pine.
2. Скомпилируйте скрипт в Pine Script v6 и добавьте индикатор на график.
3. Для графика BINANCE:BTCUSDT выберите reference symbol OKX:BTCUSDT (тот же инструмент и таймфрейм, другая биржа).
4. Сверьте таблицу статуса и deviation. Проверьте сценарии отсутствующего reference, другой биржи, другого тикера и искусственно малого tolerance.
5. Не включайте JSON alerts и не создавайте webhook alert до отдельной проверки и утверждения принимающего endpoint.

TradingView требует, чтобы оператор отдельно создал alert из условия **Any alert() function call**; наличие функции alert() в скрипте само по себе alert не активирует. См. официальные документы: [Alerts](https://www.tradingview.com/pine-script-docs/faq/alerts/) и [Bar states](https://www.tradingview.com/pine-script-docs/concepts/bar-states/).

## Состояние интеграции

В текущей инфраструктуре не найден проверенный POST receiver для TradingView. Дополнительно: центральный ACAT integration registry уже имеет pre-existing YAML parse error в секции 3A.26 (ошибка воспроизводится на main и не внесена этим PR); новая запись добавлена текстуально, но полный YAML parse реестра пока не подтверждён. Исправление старого parse error выделяется в отдельную задачу. Развёрнутый Worker autonomous-crypto-agi-trader принимает только GET/HEAD и не имеет ingestion route; его исходники не обнаружены в подключённом GitHub-репозитории. Поэтому этот PR намеренно не меняет Worker, не создаёт новый Worker и не включает webhook.

Следующий этап после ручной компиляции Pine — проверить происхождение и source-control существующего Worker, затем подготовить отдельный reviewed POST endpoint с schema validation, rate limit, freshness, deduplication и серверной HMAC-фиксацией принятого payload. HMAC на стороне receiver защищает downstream целостность, но не доказывает криптографическую подлинность первоначального отправителя TradingView.

## Проверки

- Ruby standard-library contract suite.
- JSON parse schema + fixture in GitHub Actions.
- Static Pine contract checks (version, security request policy, alert gate, no execution functions).

Static CI checks **не являются Pine compiler**. Результат Pine Editor compile, реальный TradingView alert delivery, receiver connectivity и production deployment пока не подтверждены.
