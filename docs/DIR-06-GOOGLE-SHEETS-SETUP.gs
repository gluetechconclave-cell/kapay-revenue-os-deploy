/**
 * KAPAY DIR-06 — Google Sheets initializer
 * Run setupKapayDir06() from Extensions → Apps Script in a blank spreadsheet.
 * This creates the named operational tabs and starter headers.
 * No credentials, secrets, or private affiliate URLs are written here.
 */
function setupKapayDir06() {
  const ss = SpreadsheetApp.getActiveSpreadsheet();
  const sheets = {
    'Регистрации': ['Партнёрская сеть','Официальная регистрация','Статус регистрации','Приоритет','Дата заявки','Аккаунт подтверждён','Следующее действие','Владелец шага','Кабинет','Application ID','Официальная инструкция','Заметки'],
    'Программы': ['Программа','Рекламодатель','Сеть','Официальный сайт','Статус заявки','География','Модель комиссии','Комиссия','Cookie / attribution','Payout / threshold','Traffic restrictions','Источник проверки','Дата проверки','Следующее действие','Личная affiliate-ссылка (ограниченный доступ)'],
    'Интеграции': ['Продукт','Назначение','Статус','Ссылка','Текущая конфигурация','Требуемое действие','Ответственный'],
    'Контроль запуска': ['Задача','Ответственный','Статус','Дедлайн','Блокер','Подтверждение'],
    'Сводка': ['Метрика','Значение','Валюта','Период','Источник / комментарий']
  };
  Object.keys(sheets).forEach(name => {
    let sh = ss.getSheetByName(name);
    if (!sh) sh = ss.insertSheet(name);
    sh.clear();
    sh.getRange(1,1,1,sheets[name].length).setValues([sheets[name]]);
    sh.setFrozenRows(1);
    sh.getRange(1,1,1,sheets[name].length).setFontWeight('bold').setBackground('#243B5A').setFontColor('#FFFFFF').setWrap(true);
    sh.autoResizeColumns(1,sheets[name].length);
    sh.getRange(1,1,Math.max(sh.getMaxRows(),2),sheets[name].length).createFilter();
  });
  const rows = [
    ['PartnerStack','https://partnerstack.com/partners-and-publishers','Не начата','Высокий','','Не подтверждено','Создать publisher account и заполнить Network Profile','Владелец','','','https://support.partnerstack.com/hc/en-us/articles/20574018677395-Joining-the-PartnerStack-Network',''],
    ['Awin','https://ui.awin.com/publisher-signup/en/awin/','Не начата','Средний','','Не подтверждено','Проверить требования, рынок и возможные сборы','Владелец','','','https://success.awin.com/s/article/How-do-I-join-Awin-as-a-Publisher?language=en_US',''],
    ['impact.com','https://app.impact.com/signup/none/create-new-mediapartner-account-flow.ihtml?execution=e3s1#/?viewkey=signUpStart','Не начата','Средний','','Не подтверждено','Создать media partner account; пройти verification','Владелец','','','https://impact.com/downloads/ebooks/getting-started-on-impact-com-ebook-0722.pdf','']
  ];
  ss.getSheetByName('Регистрации').getRange(2,1,rows.length,rows[0].length).setValues(rows);
  ss.setActiveSheet(ss.getSheetByName('Регистрации'));
}
