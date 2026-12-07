import { demoCategories, demoRecordCount } from './demoData';

export default function DemoDataWorkspace() {
  return (
    <section className="demo-workspace" aria-labelledby="demo-data-title">
      <div className="demo-warning" role="note">
        <strong>ИЗОЛИРОВАННЫЕ ТЕСТОВЫЕ ДАННЫЕ</strong>
        <p>Все записи синтетические. Они не сохраняются в Supabase, не участвуют в реальной аналитике и не запускают платежи, публикации или внешние интеграции.</p>
      </div>
      <div className="demo-summary">
        <div><span>Категорий</span><strong>{demoCategories.length}</strong></div>
        <div><span>Тестовых записей</span><strong>{demoRecordCount}</strong></div>
        <div><span>Записей в БД</span><strong>0</strong></div>
      </div>
      {demoCategories.map((category) => (
        <section className="demo-category" key={category.key} aria-labelledby={`demo-${category.key}`}>
          <div className="demo-category-heading"><h2 id={`demo-${category.key}`}>{category.title}</h2><span>{category.records.length} записей</span></div>
          <div className="demo-table-wrap">
            <table className="demo-table">
              <thead><tr><th>ID</th><th>Наименование</th><th>Статус</th><th>Описание</th></tr></thead>
              <tbody>{category.records.map((record) => <tr key={record.id}><td><code>{record.id}</code></td><td>{record.name}</td><td><span className="demo-status">{record.status}</span></td><td>{record.detail}</td></tr>)}</tbody>
            </table>
          </div>
        </section>
      ))}
    </section>
  );
}
