export type DemoRecord = { id: string; name: string; status: string; detail: string };

const records = (prefix: string, names: string[], statuses: string[], details: string[]): DemoRecord[] =>
  names.map((name, index) => ({
    id: `DEMO-${prefix}-${String(index + 1).padStart(2, '0')}`,
    name,
    status: statuses[index % statuses.length],
    detail: details[index % details.length]
  }));

export const demoCategories = [
  { key: 'accounts', title: 'CRM · Компании', records: records('ACC', ['Северный Маяк','Вектор Плюс','Орбита Диджитал','Мастерская Потока','Альфа Контент'], ['prospect','active','inactive','former','prospect'], ['SaaS · Россия','Маркетинг · Казахстан','E-commerce · Россия','Образование · Сербия','Медиа · ОАЭ']) },
  { key: 'contacts', title: 'CRM · Контакты', records: records('CON', ['Анна Смирнова','Илья Волков','Мария Орлова','Денис Крылов','Елена Морозова'], ['new','qualified','in_progress','qualified','new'], ['Маркетинг-директор','Основатель','Руководитель продаж','Операционный директор','Performance lead']) },
  { key: 'leads', title: 'Продажи · Лиды', records: records('LEAD', ['Аудит рекламных кампаний','Автоматизация CRM','SEO-сопровождение','Контентная система','Монетизация трафика'], ['new','qualified','in_progress','converted','lost'], ['Сайт · входящий','Telegram · рекомендация','Партнёр · referral','Форма · заявка','Ручной импорт']) },
  { key: 'opportunities', title: 'Продажи · Сделки', records: records('OPP', ['Пилот по Яндекс Директ','Внедрение Revenue OS','SEO-контракт','Контент-производство','Affiliate-партнёрство'], ['discovery','proposal','negotiation','won','new'], ['35 000 RUB','90 000 RUB','60 000 RUB','45 000 RUB','25 000 RUB']) },
  { key: 'tasks', title: 'Операции · Задачи', records: records('TASK', ['Проверить UTM-разметку','Согласовать медиаплан','Подготовить отчёт','Проверить интеграцию','Обновить базу офферов'], ['todo','in_progress','done','blocked','todo'], ['Высокий приоритет','Обычный приоритет','Выполнено','Ожидает доступа','Плановая задача']) },
  { key: 'projects', title: 'Операции · Проекты', records: records('PROJ', ['Запуск рекламного кабинета','CRM для отдела продаж','SEO-рост сайта','Content Factory MVP','Affiliate-пилот'], ['planning','active','on_hold','completed','active'], ['Этап 1 · Подготовка','Этап 2 · Реализация','Ожидает согласования','Тестовый проект','Этап 1 · Измерение']) },
  { key: 'activities', title: 'Операции · Активности', records: records('ACT', ['Вводный звонок','Отправка предложения','Демонстрация системы','Письмо партнёру','Разбор результатов'], ['call','email','meeting','message','note'], ['20 минут','Коммерческое предложение','Демо · Preview','Первичный контакт','Внутренняя заметка']) },
  { key: 'offers', title: 'Монетизация · Офферы', records: records('OFFER', ['Аудит рекламы','Настройка аналитики','SEO-спринт','Автоматизация процессов','Контент-пакет'], ['active','active','draft','active','paused'], ['Разовая услуга','Разовая услуга','Пакет услуг','Проектная работа','Ежемесячно']) },
  { key: 'advertisers', title: 'Монетизация · Рекламодатели', records: records('ADV', ['Demo AdTech One','Demo Market Two','Demo SaaS Three','Demo Media Four','Demo Retail Five'], ['active','prospect','active','paused','prospect'], ['Тестовый рекламодатель','Тестовый рекламодатель','Тестовый рекламодатель','Тестовый рекламодатель','Тестовый рекламодатель']) },
  { key: 'campaigns', title: 'Монетизация · Кампании', records: records('CAMP', ['Поиск · Бренд','Ретаргетинг · Demo','Контент · Обзор','Партнёрская воронка','Shorts · Трафик'], ['active','draft','paused','active','completed'], ['Поиск','Ретаргетинг','Контент','Affiliate','Видео']) },
  { key: 'tracking', title: 'Монетизация · Tracking-ссылки', records: records('LINK', ['demo-search-01','demo-social-02','demo-email-03','demo-video-04','demo-partner-05'], ['active','active','draft','active','paused'], ['utm_source=search','utm_source=social','utm_medium=email','utm_medium=video','utm_source=partner']) },
  { key: 'applications', title: 'Монетизация · Партнёрские заявки', records: records('APP', ['Demo Network Alpha','Demo Program Beta','Demo Network Gamma','Demo Program Delta','Demo Network Epsilon'], ['submitted','under_review','approved','changes_required','draft'], ['Сеть · тест','Программа · тест','Сеть · тест','Программа · тест','Сеть · тест']) },
  { key: 'content', title: 'Монетизация · Affiliate-контент', records: records('CONTENT', ['Обзор инструмента A','Сравнение платформ B/C','Лендинг автоматизации','Пост о кейсе','Видео-инструкция'], ['draft','review','scheduled','published','idea'], ['Статья','Сравнение','Landing page','Social post','Video']) },
  { key: 'clicks', title: 'Аналитика · Клики', records: records('CLICK', ['Клик · search','Клик · social','Клик · email','Клик · video','Клик · partner'], ['valid','valid','valid','test','valid'], ['Поисковый трафик','Социальная сеть','Email-рассылка','ТЕСТОВОЕ СОБЫТИЕ','Партнёрский источник']) },
  { key: 'conversions', title: 'Аналитика · Конверсии', records: records('CONV', ['Заявка · demo 01','Регистрация · demo 02','Покупка · demo 03','Лид · demo 04','Заказ · demo 05'], ['pending','approved','approved','rejected','pending'], ['Тестовая конверсия · 1 500 RUB','Тестовая конверсия · 990 RUB','Тестовая конверсия · 2 490 RUB','Тестовая конверсия · 0 RUB','Тестовая конверсия · 3 900 RUB']) },
  { key: 'commissions', title: 'Финансы · Комиссии', records: records('COMM', ['Комиссия · demo 01','Комиссия · demo 02','Комиссия · demo 03','Комиссия · demo 04','Комиссия · demo 05'], ['pending','approved','rejected','reversed','paid'], ['100 RUB · тест','250 RUB · тест','75 RUB · тест','40 RUB · тест','180 RUB · тест']) },
  { key: 'payouts', title: 'Финансы · Выплаты', records: records('PAY', ['Выплата · demo 01','Выплата · demo 02','Выплата · demo 03','Выплата · demo 04','Выплата · demo 05'], ['pending','processing','failed','cancelled','paid'], ['ТЕСТ · не платёж','ТЕСТ · не платёж','ТЕСТ · не платёж','ТЕСТ · не платёж','ТЕСТ · не платёж']) }
] as const;

export const demoRecordCount = demoCategories.reduce((total, category) => total + category.records.length, 0);
