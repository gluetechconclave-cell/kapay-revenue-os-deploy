import { cleanup, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it } from 'vitest';
import LegalDisclaimer from './LegalDisclaimer';

afterEach(cleanup);

describe('Legal disclaimer', () => {
  it('shows the complete expanded notice on registration', () => {
    render(<LegalDisclaimer placement="registration" />);
    const details = screen.getByText('Условия использования и развернутый дисклеймер').closest('details');
    expect(details).toHaveAttribute('open');
    expect(screen.getByText(/статьи 437 Гражданского кодекса РФ/)).toBeInTheDocument();
    expect(screen.getByText(/Демонстрационные данные и примеры/)).toBeInTheDocument();
    expect(screen.getByText(/передаваемые данные и последствия их использования/)).toBeInTheDocument();
    expect(screen.getByText(/ответственность, которую нельзя исключить по закону/)).toBeInTheDocument();
  });

  it('renders the same full notice in the global footer, initially collapsed', () => {
    render(<LegalDisclaimer placement="footer" />);
    const details = screen.getByText(/Дисклеймер · условия использования/).closest('details');
    expect(details).not.toHaveAttribute('open');
    expect(details?.querySelectorAll('p')).toHaveLength(4);
  });
});
