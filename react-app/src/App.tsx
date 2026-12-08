import { Navigate, NavLink, Route, Routes, useParams } from 'react-router-dom';
import DirectionsPanel from './features/directions/DirectionsPanel';
import AccountsPanel from './features/accounts/AccountsPanel';
import ContactsPanel from './features/contacts/ContactsPanel';
import SalesWorkspace from './features/sales/SalesWorkspace';
import OperationsWorkspace from './features/operations/OperationsWorkspace';
import MonetizationWorkspace from './features/monetization/MonetizationWorkspace';
import AnalyticsWorkspace from './features/analytics/AnalyticsWorkspace';
import DemoDataWorkspace from './features/demo/DemoDataWorkspace';
import WorkspaceMembersPanel from './features/workspaces/WorkspaceMembersPanel';
import WorkspaceInvitePage from './features/workspaces/WorkspaceInvitePage';
import WorkspaceAuditPanel from './features/workspaces/WorkspaceAuditPanel';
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
  const { enabled, memberships, activeWorkspace, setActiveWorkspaceId, can } = useWorkspace();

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
        {enabled && can('members.manage') && (
          <NavLink className="workspace-settings-link" to="/settings/members">Участники</NavLink>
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
            {enabled && can('members.manage') && <NavLink to="/settings/members" className={({ isActive }) => isActive ? 'nav-link active' : 'nav-link'}>Участники</NavLink>}
            {enabled && import.meta.env.VITE_ENABLE_WORKSPACE_AUDIT_UI === 'true' && (can('audit.operations.read') || can('audit.finance.read') || can('audit.security.read')) && <NavLink to="/audit" className={({ isActive }) => isActive ? 'nav-link active' : 'nav-link'}>Журнал аудита</NavLink>}
          </nav>
        </aside>
        <main className="main-content">
          <Routes>
            <Route path="/workspace-invite" element={<WorkspaceInvitePage />} />
            <Route path="/settings/members" element={<WorkspaceMembersPanel />} />
            <Route path="/audit" element={<WorkspaceAuditPanel />} />
            <Route path="/" element={<Navigate to="/overview" replace />} />
            <Route path="/:category" element={<CategoryPage />} />
            <Route path="*" element={<Navigate to="/overview" replace />} />
          </Routes>
          <footer>React опубликован только в изолированном Preview. Production-версия не изменена.</footer>
        </main>
      </div>
    </div>
  );
}
