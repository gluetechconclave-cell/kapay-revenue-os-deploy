import React from 'react';
import ReactDOM from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import App from './App';
import AuthGate from './features/auth/AuthGate';
import { AuthProvider } from './features/auth/AuthProvider';
import WorkspaceProvider from './features/workspaces/WorkspaceProvider';
import { WorkspaceInviteTokenProvider } from './features/workspaces/WorkspaceInviteTokenProvider';
import LegalDisclaimer from './LegalDisclaimer';
import './styles.css';

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      retry: 1,
      refetchOnWindowFocus: false,
      staleTime: 30_000
    }
  }
});

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <QueryClientProvider client={queryClient}>
      <BrowserRouter>
        <AuthProvider>
          <WorkspaceInviteTokenProvider>
            <>
              <AuthGate>
                <WorkspaceProvider>
                  <App />
                </WorkspaceProvider>
              </AuthGate>
              <LegalDisclaimer placement="footer" />
            </>
          </WorkspaceInviteTokenProvider>
        </AuthProvider>
      </BrowserRouter>
    </QueryClientProvider>
  </React.StrictMode>
);
