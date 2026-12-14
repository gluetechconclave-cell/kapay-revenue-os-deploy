import { lazy, Suspense } from 'react';
import { Navigate, NavLink, Route, Routes, useParams } from 'react-router-dom';
const DirectionsPanel = lazy(() => import('./features/directions/DirectionsPanel'));
const AccountsPanel = lazy(() => import('./features/accounts/AccountsPanel'));
const ContactsPanel = lazy(() => import('./features/contacts/ContactsPanel'));
const SalesWorkspace = lazy(() => import('./features/sales/SalesWorkspace'));
const OperationsWorkspace = lazy(() => import('./features/operations/OperationsWorkspace'));
const MonetizationWorkspace = lazy(() => import('./features/monetization/MonetizationWorkspace'));
const AnalyticsWorkspace = lazy(() => import('./features/analytics/AnalyticsWorkspace'));
const DemoDataWorkspace = lazy(() => import('./features/demo/DemoDataWorkspace'));
import { useWorkspace } from './features/workspaces/WorkspaceProvider';

const categories = [
  { path: 'overview', label: 'Обзор' },
  { path: 'crm', label: 'CRM' },
  { path: 'sales', label: 'Продажи' },
  { path: 'operations', label: 'Операции' },
  { path: 'monetization', label: 'Монетизация' },
  { path: 'analytics', label: 'Аналитика' },
  { path: 'demo', label: 'Тестовые данные' }
] as const;

function CategoryPage() {
  const { category } = useParams();
  const selected = categories.find((item) => item.path === category);
  if (!selected) return <Navigate to="/overview" replace />;

  return (
    <section className="workspace" aria-labelledby="workspace-title">
      <p className="eyebrow">Рабочая область</p>
      <h1 id="workspace-title">{selected.label}</h1>
      <p>Изолированная React-основа. Функциональные модули будут переноситься поэтапно после проверки совместимости с действующей версией.</p>
      {category === 'overview' && <DirectionsPanel />}
      {category === 'crm' && <><AccountsPanel /><ContactsPanel /></>}
      {category === 'sales' && <SalesWorkspace />}
      {category === 'operations' && <OperationsWorkspace />}
      {category === 'monetization' && <MonetizationWorkspace />}
      {category === 'analytics' && <AnalyticsWorkspace />}
      {category === 'demo' && <DemoDataWorkspace />}
    </section>
  );
}

export default function App() {
  const { enabled, memberships, activeWorkspace, setActiveWorkspaceId } = useWorkspace();

  return (
    <div className="app-shell">
      <header className="topbar">
        <div>
          <p className="brand">KAPAY Revenue OS</p>
          <p className="environment">React foundation · Preview only</p>
        </div>
        {enabled && activeWorkspace && (
          <label className="workspace-switcher" htmlFor="active-workspace">
            <span>Рабочая область</span>
            <select
              id="active-workspace"
              value={activeWorkspace.workspace_id}
              onChange={(event) => setActiveWorkspaceId(event.target.value)}
            >
              {memberships.map((membership) => (
                <option key={membership.workspace_id} value={membership.workspace_id}>
                  {membership.workspace_name} · {membership.role}
                </option>
              ))}
            </select>
          </label>
        )}
        <span className="status">Изолированная среда</span>
      </header>
      <div className="layout">
        <aside className="sidebar" aria-label="Основные категории">
          <p className="sidebar-title">РАЗДЕЛЫ</p>
          <nav>
            {categories.map((category) => (
              <NavLink
                key={category.path}
                to={`/${category.path}`}
                className={({ isActive }) => isActive ? 'nav-link active' : 'nav-link'}
              >
                {category.label}
              </NavLink>
            ))}
          </nav>
        </aside>
        <main className="main-content">
          <Suspense fallback={<p role="status">Загружаем раздел…</p>}>
            <Routes>
              <Route path="/" element={<Navigate to="/overview" replace />} />
              <Route path="/:category" element={<CategoryPage />} />
              <Route path="*" element={<Navigate to="/overview" replace />} />
            </Routes>
          </Suspense>
          <footer>React опубликован только в изолированном Preview. Production-версия не изменена.</footer>
        </main>
      </div>
    </div>
  );
}
