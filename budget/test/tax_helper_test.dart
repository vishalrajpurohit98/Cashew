import 'package:budget/struct/taxHelper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tax year runs April to March', () {
    var dec = taxYear(DateTime(2026, 12, 5));
    expect(dec.start, DateTime(2026, 4, 1));
    expect(dec.end, DateTime(2027, 3, 31));
    expect(dec.label, "2026-27");
    expect(taxYear(DateTime(2027, 2, 1)).label, "2026-27");
    expect(taxYear(DateTime(2026, 12, 5), offset: -1).label, "2025-26");
  });

  test('limits', () {
    expect(taxSectionLimit("80C"), 150000);
    expect(taxSectionLimit("NPS"), 50000);
    expect(taxSectionLimit("80D"), 25000);
    expect(taxSectionLimit("80D", includeParents: true, parentsSenior: true),
        75000);
    expect(taxSectionLimit("80D", selfSenior: true), 50000);
  });

  test('categories or #tags count', () {
    TaxSection s = taxSections.first;
    expect(
        countsForTaxSection(s,
            categoryPk: "insurance",
            title: "LIC",
            note: "",
            chosenCategoryPks: ["insurance"]),
        isTrue);
    expect(
        countsForTaxSection(s,
            categoryPk: "other",
            title: "PPF deposit",
            note: "yearly #80C",
            chosenCategoryPks: []),
        isTrue);
    expect(
        countsForTaxSection(s,
            categoryPk: "other",
            title: "Groceries",
            note: "",
            chosenCategoryPks: ["insurance"]),
        isFalse);
  });
}
