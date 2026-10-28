import 'package:flutter_test/flutter_test.dart';
import 'package:jjp_ingenieria/features/projects/domain/project_financials.dart';

ProjectFinancials financials({num? internal, num? client, String currency = 'COP'}) =>
    ProjectFinancials(
      projectId: 'project-804',
      internalBudgetAmount: internal,
      clientBudgetAmount: client,
      currency: currency,
      createdBy: 'admin',
      updatedBy: 'admin',
    );

void main() {
  group('ProjectFinancials', () {
    test('accepts independent valid internal and client budgets', () {
      final item = financials(internal: 85000000, client: 110000000);
      expect(item.validate(), isNull);
      expect(item.internalBudgetAmount, isNot(item.clientBudgetAmount));
    });

    test('accepts legacy projects with both amounts unset', () {
      expect(financials().validate(), isNull);
    });

    test('rejects negative values', () {
      expect(financials(internal: -1).validate(), isNotNull);
      expect(financials(client: -1).validate(), isNotNull);
    });

    test('requires COP for this first financial version', () {
      expect(financials(currency: 'USD').validate(), isNotNull);
    });

    test('formats and parses Colombian money without persisting separators', () {
      expect(formatCop(85000000), r'$ 85.000.000');
      expect(copAmountOrNull('85.000.000'), 85000000);
      expect(copAmountOrNull(''), isNull);
    });
  });
}
