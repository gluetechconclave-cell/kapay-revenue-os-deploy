import { useDirections } from './useDirections';

export default function DirectionsPanel() {
  const { data, isLoading, isError } = useDirections();

  return (
    <section className="directions-panel" aria-labelledby="directions-title">
      <div className="directions-heading">
        <h2 id="directions-title">Активные направления</h2>
        <span>{isLoading ? 'Загрузка…' : String(data?.length ?? 0) + ' активных'}</span>
      </div>
      {isLoading && <p role="status">Загружаем направления из Supabase…</p>}
      {isError && <p role="alert">Не удалось загрузить направления. Проверьте доступ и повторите попытку.</p>}
      {!isLoading && !isError && !data?.length && <p>Активных направлений пока нет.</p>}
      {!!data?.length && (
        <ul className="direction-list">
          {data.map((direction) => (
            <li key={direction.id}>
              <span className="direction-code">{direction.code}</span>
              <span>{direction.name}</span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
