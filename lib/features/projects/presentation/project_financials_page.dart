import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/app_empty_state.dart';
import '../../../shared/widgets/app_error_state.dart';
import '../../../shared/widgets/app_loader.dart';
import '../../quotes/presentation/project_quote_pages.dart'
    show projectQuoteProvider;
import '../../users/domain/user_profile.dart';
import '../domain/project.dart';
import '../domain/project_financials.dart';
import 'project_providers.dart';

class ProjectFinancialsPage extends ConsumerStatefulWidget {
  const ProjectFinancialsPage({required this.projectId, super.key});
  final String projectId;

  @override
  ConsumerState<ProjectFinancialsPage> createState() =>
      _ProjectFinancialsPageState();
}

class _ProjectFinancialsPageState extends ConsumerState<ProjectFinancialsPage> {
  final _form = GlobalKey<FormState>();
  final _internal = TextEditingController();
  final _client = TextEditingController();
  bool _loaded = false;

  @override
  void dispose() {
    _internal.dispose();
    _client.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final project = ref.watch(projectProvider(widget.projectId));
    final financials = ref.watch(projectFinancialsProvider(widget.projectId));
    final action = ref.watch(projectFinancialsActionProvider);
    final user = ref.watch(currentUserProvider);
    return project.when(
      loading: () => const Scaffold(body: AppLoader()),
      error: (error, _) => Scaffold(
        body: AppErrorState(
          error: error,
          title: 'No fue posible cargar la obra.',
          onRetry: () => ref.invalidate(projectProvider(widget.projectId)),
        ),
      ),
      data: (item) {
        if (item == null || user == null) {
          return const Scaffold(
              body: AppEmptyState(
                  message: 'Esta información ya no está disponible.',
                  icon: Icons.find_in_page_outlined));
        }
        final allowed = user.role == UserRole.admin ||
            (user.role == UserRole.manager && item.managerId == user.uid);
        if (!allowed) {
          return const Scaffold(
              body: Center(child: Text('No tienes permiso para esta información.')));
        }
        final data = financials.valueOrNull;
        final quote = ref.watch(projectQuoteProvider(widget.projectId));
        if (!_loaded && !financials.isLoading && !quote.isLoading) {
          _loaded = true;
          _internal.text = _editableCop(data?.internalBudgetAmount);
          // Obras con cotización importada antes de que se llenara solo:
          // se propone el total cotizado como presupuesto del cliente.
          _client.text = _editableCop(data?.clientBudgetAmount ??
              quote.valueOrNull?.clientBudgetAmount);
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Información financiera')),
          body: !_loaded
              ? const AppLoader()
              : Form(
                  key: _form,
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      Text(item.name, style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 12),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Valores opcionales. Se almacenan sin formato.',
                                style: TextStyle(color: AppColors.muted)),
                            const SizedBox(height: 16),
                            _amountField(_internal, 'PRESUPUESTO INTERNO'),
                            _amountField(_client, 'PRESUPUESTO CLIENTE'),
                            const Text('MONEDA: COP',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                      if (action.hasError) ...[
                        const SizedBox(height: 12),
                        Text('${action.error}',
                            style: const TextStyle(color: AppColors.danger)),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: action.isLoading ? null : () => _save(item),
                        child: Text(action.isLoading ? 'Guardando...' : 'Guardar'),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Future<void> _save(Project project) async {
    if (!_form.currentState!.validate()) return;
    final success = await ref.read(projectFinancialsActionProvider.notifier).save(
          project,
          internalBudgetAmount: copAmountOrNull(_internal.text),
          clientBudgetAmount: copAmountOrNull(_client.text),
        );
    if (mounted && success) context.pop();
  }
}

class ProjectFinancialsSummaryCard extends ConsumerWidget {
  const ProjectFinancialsSummaryCard({required this.projectId, super.key});
  final String projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final financials = ref.watch(projectFinancialsProvider(projectId));
    final quote = ref.watch(projectQuoteProvider(projectId)).valueOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _SectionHeading('Información financiera'),
      AppCard(
        child: financials.when(
          loading: () => const Padding(
              padding: EdgeInsets.all(8), child: CircularProgressIndicator()),
          error: (_, __) => const Text('No fue posible cargar la información financiera.'),
          data: (data) => Column(children: [
            _financeRow('Presupuesto interno', formatCop(data?.internalBudgetAmount,
                currency: data?.currency ?? 'COP')),
            if (data?.clientBudgetAmount == null && quote != null)
              _financeRow('Presupuesto cliente (cotización)',
                  formatCop(quote.clientBudgetAmount))
            else
              _financeRow('Presupuesto cliente', formatCop(data?.clientBudgetAmount,
                  currency: data?.currency ?? 'COP')),
            _financeRow('Moneda', data?.currency ?? 'COP'),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => context.push('/projects/$projectId/financials'),
                icon: const Icon(Icons.edit_outlined),
                label: Text(data == null ? 'Configurar' : 'Editar'),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium));
}

Widget _financeRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(color: AppColors.muted))),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    ]));

Widget _amountField(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [_CopInputFormatter()],
      decoration: InputDecoration(labelText: label, prefixText: '\$ '),
      validator: (value) => copAmountOrNull(value ?? '') == null ||
              copAmountOrNull(value ?? '')! >= 0
          ? null
          : 'Ingresa un valor válido.',
    ));

String _editableCop(num? amount) =>
    amount == null ? '' : formatCop(amount).replaceFirst(r'$ ', '');

class _CopInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final reversed = digits.split('').reversed.toList();
    final groups = <String>[];
    for (var index = 0; index < reversed.length; index += 3) {
      groups.add(reversed.skip(index).take(3).toList().reversed.join());
    }
    final text = groups.reversed.join('.');
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
