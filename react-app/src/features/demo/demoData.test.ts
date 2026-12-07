import { describe, expect, it } from 'vitest';
import { demoCategoryKeys, demoSnapshotRecordCount } from './demoSnapshot';

describe('versioned account demo snapshot contract', () => {
  it('keeps the starter journey compact with one entity per product category', () => {
    expect(demoCategoryKeys).toHaveLength(17);
    expect(new Set(demoCategoryKeys).size).toBe(17);
    expect(demoSnapshotRecordCount).toBe(17);
  });

  it('covers the complete lead-to-profit journey', () => {
    expect(demoCategoryKeys).toContain('accounts');
    expect(demoCategoryKeys).toContain('leads');
    expect(demoCategoryKeys).toContain('opportunities');
    expect(demoCategoryKeys).toContain('campaigns');
    expect(demoCategoryKeys).toContain('tracking');
    expect(demoCategoryKeys).toContain('clicks');
    expect(demoCategoryKeys).toContain('conversions');
    expect(demoCategoryKeys).toContain('commissions');
    expect(demoCategoryKeys).toContain('payouts');
  });
});
