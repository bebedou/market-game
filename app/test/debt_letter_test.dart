import 'package:engine/engine.dart';
// To leave a company a bill beyond its cash.
import 'package:engine/src/accounting/ledger.dart' show Ledger;
import 'package:engine/src/state/orders.dart' show Payable;
import 'package:engine/src/systems/settlement.dart' show bill;
import 'package:flutter_test/flutter_test.dart';
import 'package:market_game/src/controller.dart';
import 'package:market_game/src/mail.dart';

import 'support.dart';

void main() {
  test('a CEO whose company holds less than what falls due writes to the '
      'owner, offering to stop borrowing or to have the shortfall put in', () {
    final simulation = Simulation.newGame(prototype, seed: 1);
    final player = simulation.world.player;
    const company = CompanyId(0);
    simulation
      ..submit(
        HireDirector(
          player,
          company: company,
          grade: prototype.directors!.grades.last.id,
          strategy: prototype.strategies
              .firstWhere((s) => s.key == 'balanced')
              .id,
          managerGrade: prototype.managers.grades.last.id,
          growth: Growth.open,
          payout: false,
          borrows: true,
        ),
      )
      ..submit(
        TakeLoan(
          player,
          company: company,
          amount: Money.parse('10000.00'),
          termMonths: 60,
          guarantee: true,
        ),
      );
    expect(simulation.step().rejections, isEmpty);
    final books = simulation.world.companies[company.index];
    final shortfall = Money.parse('5000.00');
    bill(
      Ledger(simulation.today),
      books,
      AccountKind.spending,
      Payable(
        creditor: simulation.world.elsewhere.partyRef,
        creditorAccount: AccountKind.revenue,
        reason: EntryReason.office,
        amount: books.accounts[AccountKind.cash] + shortfall,
        due: simulation.today,
      ),
    );
    final game = SimulationController(prototype, simulation);
    final letter = mailOf(game).firstWhere((mail) => mail.key == 'debt 0');
    expect(letter.subject, contains('borrowing is a risk'));
    final commands = [for (final answer in letter.answers) answer.command];
    expect(commands.whereType<HireDirector>().single.borrows, isFalse);
    expect(
      commands.whereType<InjectCapital>().single.amount >= shortfall,
      isTrue,
    );
  });

  test('a CEO not allowed to borrow writes no such letter', () {
    final simulation = Simulation.newGame(prototype, seed: 1);
    final player = simulation.world.player;
    simulation.submit(
      HireDirector(
        player,
        company: const CompanyId(0),
        grade: prototype.directors!.grades.last.id,
        strategy: prototype.strategies
            .firstWhere((s) => s.key == 'balanced')
            .id,
        managerGrade: prototype.managers.grades.last.id,
        growth: Growth.open,
        payout: false,
      ),
    );
    simulation.step();
    final game = SimulationController(prototype, simulation);
    expect(mailOf(game).where((mail) => mail.key.startsWith('debt ')), isEmpty);
  });
}
