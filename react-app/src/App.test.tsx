import { render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { describe, expect, it, vi } from 'vitest';

vi.mock('./features/directions/DirectionsPanel', () => ({ default: () => null }));
vi.mock('./features/accounts/AccountsPanel', () => ({ default: () => null }));
vi.mock('./features/contacts/ContactsPanel', () => ({ default: () => null }));
vi.mock('./features/sales/SalesWorkspace', () => ({ default: () => null }));
vi.mock('./features/operations/OperationsWorkspace', () => ({ default: () => null }));
vi.mock('./features/monetization/MonetizationWorkspace', () => ({ default: () => null }));
vi.mock('./features/analytics/AnalyticsWorkspace', () => ({ default: () => null }));
import App from './App';
describe('React foundation navigation',()=>{it('renders all six top-level categories',()=>{render(<MemoryRouter initialEntries={['/overview']}><App/></MemoryRouter>);for(const label of ['Обзор','CRM','Продажи','Операции','Монетизация','Аналитика'])expect(screen.getByRole('link',{name:label})).toBeInTheDocument();});it('opens the selected category workspace',()=>{render(<MemoryRouter initialEntries={['/monetization']}><App/></MemoryRouter>);expect(screen.getByRole('heading',{name:'Монетизация'})).toBeInTheDocument();});});