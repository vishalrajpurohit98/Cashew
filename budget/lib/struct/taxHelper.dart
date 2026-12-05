// Tax-saving deductions under India's Income-tax Act, 2025 (in force from
// 1 April 2026), with the old 1961 section numbers people know. Pure Dart.

class TaxSection {
  const TaxSection({
    required this.key,
    required this.title,
    required this.section,
    required this.examples,
    required this.tags,
  });
  final String key;
  final String title;
  // "Section 123 (was 80C)"
  final String section;
  final String examples;
  // Words in a transaction's title or note that count it here, e.g. "#80C"
  final List<String> tags;
}

const List<TaxSection> taxSections = [
  TaxSection(
    key: "80C",
    title: "Investments and insurance",
    section: "Section 123 (was 80C)",
    examples:
        "PPF, ELSS, EPF, life insurance, NSC, Sukanya Samriddhi, tuition fees, home loan principal",
    tags: ["#80c", "#123"],
  ),
  TaxSection(
    key: "80D",
    title: "Health insurance",
    section: "Section 126 (was 80D)",
    examples: "Health insurance premiums, preventive health check-ups",
    tags: ["#80d", "#126"],
  ),
  TaxSection(
    key: "NPS",
    title: "NPS (extra)",
    section: "Section 124 (was 80CCD(1B))",
    examples: "Your own extra NPS contributions",
    tags: ["#nps", "#80ccd", "#124"],
  ),
];

/// Yearly limit in rupees. Health insurance: ₹25,000 for you and family
/// (₹50,000 if a senior citizen), plus the same again for parents.
double taxSectionLimit(String key,
    {bool selfSenior = false,
    bool includeParents = false,
    bool parentsSenior = false}) {
  switch (key) {
    case "80C":
      return 150000;
    case "NPS":
      return 50000;
    case "80D":
      return (selfSenior ? 50000 : 25000) +
          (includeParents ? (parentsSenior ? 50000 : 25000) : 0);
  }
  return 0;
}

/// The tax year (1 April to 31 March) that [date] falls in. [offset] -1 is
/// the year before.
({DateTime start, DateTime end, String label}) taxYear(DateTime date,
    {int offset = 0}) {
  int startYear = (date.month >= 4 ? date.year : date.year - 1) + offset;
  return (
    start: DateTime(startYear, 4, 1),
    end: DateTime(startYear + 1, 3, 31),
    label: startYear.toString() +
        "-" +
        ((startYear + 1) % 100).toString().padLeft(2, "0"),
  );
}

/// Does a transaction count for [section]: its category is chosen for it,
/// or its title or note carries one of the section's tags
bool countsForTaxSection(TaxSection section,
    {required String categoryPk,
    String? subCategoryPk,
    required String title,
    required String note,
    required List<String> chosenCategoryPks}) {
  if (chosenCategoryPks.contains(categoryPk) ||
      (subCategoryPk != null && chosenCategoryPks.contains(subCategoryPk)))
    return true;
  String text = (title + " " + note).toLowerCase();
  return section.tags
      .any((tag) => RegExp(RegExp.escape(tag) + r"\b").hasMatch(text));
}
