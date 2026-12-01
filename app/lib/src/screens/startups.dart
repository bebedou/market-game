import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../controller.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../visuals.dart';
import '../widgets.dart';
import 'lab.dart' show PersonRow;
import 'software.dart' show pointsText, seriesName;

/// Start-ups, the owner's layout A of 2026-11-30: those raising on the
/// Market tab, each opening a term sheet that puts the round first, then
/// what its team has shown, then its money and owners.

/// Opens start-up [id]'s term sheet within the current tab.
void openStartup(BuildContext context, StartupView startup) =>
    context.openPage(startup.name, (_) => [StartupPage(id: startup.id)]);

/// [startup]'s field, stage and age, in a few words.
String startupLine(SimulationController game, StartupView startup) => [
  tr('software.fields.${game.content.software!.fields[startup.field].id}'),
  tr('software.stages.${startup.stage.name}'),
  tr('startups.months', {
    'count': monthsBetweenDays(startup.founded, game.today),
  }),
].join(' · ');

/// Whole months from [from] to [to].
int monthsBetweenDays(Day from, Day to) {
  final months =
      (to.date.year - from.date.year) * 12 + to.date.month - from.date.month;
  return months > 0 ? months : 0;
}

/// The start-ups raising now, for the Market tab, and the way to all of
/// them; nothing without start-ups.
class StartupsSection extends StatelessWidget {
  const StartupsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final market = game.view.softwareMarket;
    if (market == null || game.content.software?.ventures == null) {
      return const SizedBox.shrink();
    }
    final raising = [
      for (final startup in market.startups)
        if (startup.round != null && startup.end == null) startup,
    ];
    final running = market.startups.where((s) => s.end == null).length;
    return Section(
      title: tr('startups.raising', {'count': raising.length}),
      children: [
        if (raising.isEmpty) Hint(tr('startups.noneRaising')),
        for (final startup in raising.take(5)) StartupRow(startup: startup),
        IndexRow(
          icon: Icons.rocket_launch_outlined,
          title: tr('startups.all'),
          subtitle: tr('startups.allLine', {'count': running}),
          onTap: () => context.openPage(
            tr('startups.title'),
            (_) => [const StartupsPage()],
          ),
        ),
      ],
    );
  }
}

/// A start-up in a list: its name and field, its round if one is open,
/// and what it is raising or worth.
class StartupRow extends StatelessWidget {
  const StartupRow({super.key, required this.startup});

  final StartupView startup;

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final round = startup.round;
    return IndexRow(
      title: startup.name,
      subtitle: round == null
          ? startupLine(game, startup)
          : tr('startups.raisingLine', {
              'field': tr(
                'software.fields.${game.content.software!.fields[startup.field].id}',
              ),
              'series': seriesName(round.series),
              'share': percent(round.share, decimals: 0),
              'days': round.closes.number - game.today.number,
            }),
      value: round == null
          ? compactMoney(startup.worth.worth)
          : compactMoney(round.money),
      stamp: startup.yours > Fx.zero ? tr('startups.held') : null,
      onTap: () => openStartup(context, startup),
    );
  }
}

/// Every start-up: raising, the rest still running, the player's stakes and
/// how those that ended came out.
class StartupsPage extends StatelessWidget {
  const StartupsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final startups = game.view.softwareMarket?.startups ?? const [];
    final raising = [
      for (final s in startups)
        if (s.end == null && s.round != null) s,
    ];
    final running = [
      for (final s in startups)
        if (s.end == null && s.round == null) s,
    ];
    final ended = [
      for (final s in startups)
        if (s.end != null && s.stakes.isNotEmpty) s,
    ];
    final held = [
      for (final s in startups)
        if (s.end == null && s.yours > Fx.zero) s,
    ];
    final onPaper = held.fold(
      Money.zero,
      (sum, s) =>
          sum +
          s.stakes
              .where((stake) => stake.held)
              .fold(Money.zero, (sum, stake) => sum + stake.worth),
    );
    final putIn = held.fold(
      Money.zero,
      (sum, s) =>
          sum +
          s.stakes
              .where((stake) => stake.held)
              .fold(Money.zero, (sum, stake) => sum + stake.cost),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: tr('startups.yourStakes'),
          children: [
            if (held.isEmpty)
              Hint(tr('startups.noStakes'))
            else ...[
              Line(tr('startups.onPaper'), compactMoney(onPaper), strong: true),
              Line(tr('startups.putIn'), compactMoney(putIn)),
              for (final startup in held)
                IndexRow(
                  title: startup.name,
                  subtitle: tr('startups.stakeLine', {
                    'share': percent(startup.yours),
                    'field': tr(
                      'software.fields.${game.content.software!.fields[startup.field].id}',
                    ),
                  }),
                  value: _multiple(startup),
                  stamp: (startup.runway ?? 99) < 4
                      ? tr('startups.cashShort', {'count': startup.runway ?? 0})
                      : null,
                  onTap: () => openStartup(context, startup),
                ),
            ],
          ],
        ),
        Section(
          title: tr('startups.raisingNow', {'count': raising.length}),
          children: [
            if (raising.isEmpty) Hint(tr('startups.noneRaising')),
            for (final startup in raising) StartupRow(startup: startup),
          ],
        ),
        Section(
          title: tr('startups.running', {'count': running.length}),
          children: [
            for (final startup in running) StartupRow(startup: startup),
            Hint(tr('startups.howTheyWork')),
          ],
        ),
        if (ended.isNotEmpty)
          Section(
            title: tr('startups.exits'),
            children: [
              for (final startup in ended)
                Line(
                  switch (startup.end!) {
                    VentureEnd.sold => tr('startups.soldTo', {
                      'name': startup.name,
                      'buyer': startup.buyer ?? '',
                    }),
                    VentureEnd.folded => tr('startups.foldedLine', {
                      'name': startup.name,
                    }),
                    VentureEnd.bought => tr('startups.boughtLine', {
                      'name': startup.name,
                    }),
                  },
                  signedMoney(_gain(startup), cents: false),
                  color: _gain(startup).isNegative
                      ? Ledger.of(context).loss
                      : Ledger.of(context).gain,
                ),
            ],
          ),
      ],
    );
  }
}

/// What the player's stakes in [startup] came to, or are worth, over what
/// they cost, as a multiple.
String _multiple(StartupView startup) {
  final stakes = startup.stakes.where((stake) => stake.held);
  final cost = stakes.fold(Money.zero, (sum, s) => sum + s.cost);
  final worth = stakes.fold(Money.zero, (sum, s) => sum + s.worth);
  if (cost <= Money.zero) return compactMoney(worth);
  return tr('startups.times', {
    'value': (worth.cents / cost.cents).toStringAsFixed(1),
  });
}

/// What the player's stakes in an ended [startup] came to, less their cost.
Money _gain(StartupView startup) => startup.stakes.fold(
  Money.zero,
  (sum, stake) => sum + stake.worth - stake.cost,
);

/// A start-up's term sheet: the round first, then its team and what it has
/// shown, its money, and who owns it; investing, buying it, or selling a
/// stake into its round.
class StartupPage extends StatelessWidget {
  const StartupPage({super.key, required this.id});

  final SoftwareRivalId id;

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final ledger = Ledger.of(context);
    final startup = game.view.softwareMarket?.startup(id);
    if (startup == null) return Hint(tr('startups.gone'));
    final round = startup.round;
    final open = startup.end == null;
    final mine = startup.stakes.where((stake) => stake.held).toList();
    final def = game.content.software!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: startup.name,
          trailing: open
              ? null
              : Stamp(switch (startup.end!) {
                  VentureEnd.sold => tr('startups.soldStamp'),
                  VentureEnd.folded => tr('startups.foldedStamp'),
                  VentureEnd.bought => tr('startups.boughtStamp'),
                }),
          children: [
            Hint(startupLine(game, startup)),
            if (startup.end == VentureEnd.sold)
              Line(
                tr('startups.soldToLine', {'buyer': startup.buyer ?? ''}),
                compactMoney(startup.price ?? Money.zero),
              ),
          ],
        ),
        if (round != null && open)
          Section(
            title: tr('startups.theRound'),
            children: [
              Line(
                tr('startups.roundRaising', {
                  'series': seriesName(round.series),
                }),
                compactMoney(round.money),
                strong: true,
              ),
              Line(tr('startups.roundFor'), percent(round.share, decimals: 0)),
              Line(
                tr('startups.valuedAfter'),
                compactMoney(round.value + round.money),
              ),
              Line(
                tr('startups.closes'),
                tr('startups.inDays', {
                  'count': round.closes.number - game.today.number,
                }),
              ),
              Line(tr('startups.left'), compactMoney(round.left)),
              if (startup.yours > Fx.zero)
                Line(
                  tr('startups.yourShareFirst'),
                  compactMoney(round.money.times(startup.yours)),
                  hint: tr('startups.yourShareFirstHint'),
                ),
              if (round.yours > Money.zero)
                Line(tr('startups.youPutIn'), compactMoney(round.yours)),
            ],
          ),
        Section(
          title: tr('startups.team', {'count': startup.team.length}),
          children: [
            for (final person in startup.team)
              PersonRow(
                software: true,
                person: person,
                pay: person.salary,
                status: person.known ? tr('lab.shown') : tr('startups.reputed'),
              ),
            if (startup.team.isEmpty) Hint(tr('startups.noTeam')),
          ],
        ),
        Section(
          title: tr('startups.product'),
          children: [
            Line(
              tr('startups.lead'),
              tr('software.points', {'points': pointsText(startup.lead)}),
            ),
            Line(
              tr('startups.built'),
              tr('software.points', {'points': pointsText(startup.built)}),
              color: startup.built > startup.reputed
                  ? ledger.gain
                  : startup.built < startup.reputed
                  ? ledger.loss
                  : null,
            ),
            Line(
              tr('startups.reputedPace'),
              tr('software.points', {'points': pointsText(startup.reputed)}),
            ),
            Line(
              tr('startups.standardRises'),
              tr('software.points', {'points': pointsText(startup.rise)}),
            ),
            Hint(tr('startups.paceHint')),
            if (startup.status == RivalStatus.selling) ...[
              Line(
                def.fields[startup.field].business
                    ? tr('startups.seats')
                    : tr('startups.customers'),
                compactCount(startup.customers),
              ),
              Line(tr('startups.revenue'), compactMoney(startup.revenue)),
            ],
          ],
        ),
        Section(
          title: tr('startups.money'),
          children: [
            Line(tr('startups.cash'), compactMoney(startup.cash)),
            Line(tr('startups.costs'), compactMoney(startup.costs)),
            Line(tr('startups.cashLasts'), switch (startup.runway) {
              final months? => tr('startups.monthsValue', {'count': months}),
              null => tr('startups.inProfit'),
            }, color: (startup.runway ?? 99) < 6 ? ledger.loss : null),
            Line(tr('startups.worth'), compactMoney(startup.worth.worth)),
            if (startup.lastValue > Money.zero)
              Line(tr('startups.lastValue'), compactMoney(startup.lastValue)),
          ],
        ),
        Section(
          title: tr('startups.owners'),
          children: [
            Line(tr('startups.founders'), percent(startup.founders)),
            Line(
              tr('startups.otherInvestors'),
              percent(Fx.one - startup.founders - startup.yours),
            ),
            if (startup.yours > Fx.zero)
              Line(
                tr('startups.you'),
                percent(startup.yours),
                strong: true,
                hint: tr('startups.youHint', {
                  'worth': compactMoney(
                    mine.fold(Money.zero, (sum, s) => sum + s.worth),
                  ),
                  'cost': compactMoney(
                    mine.fold(Money.zero, (sum, s) => sum + s.cost),
                  ),
                }),
              ),
            for (final r in startup.rounds)
              Line(
                seriesName(r.series),
                compactMoney(r.money),
                hint: tr('startups.roundHint', {
                  'date': shortDate(r.day),
                  'value': compactMoney(r.value + r.money),
                }),
              ),
          ],
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (round != null)
                  FilledButton(
                    onPressed: () => context.openPage(
                      tr('startups.invest'),
                      (_) => [InvestPage(id: id)],
                    ),
                    child: Text(tr('startups.invest')),
                  ),
                OutlinedButton(
                  onPressed: round != null
                      ? null
                      : () => context.openPage(
                          tr('startups.buy'),
                          (_) => [BuyStartupPage(id: id)],
                        ),
                  child: Text(tr('startups.buy')),
                ),
                if (round != null && mine.isNotEmpty)
                  for (final stake in mine)
                    OutlinedButton(
                      onPressed: () async {
                        final proceeds = round.value
                            .times(stake.share)
                            .times(Fx.one - def.ventures!.sellDiscount);
                        if (await confirm(
                          context,
                          title: tr('startups.sellQuestion'),
                          body: tr('startups.sellBody', {
                            'holder': game.ownerName(stake.owner),
                            'proceeds': compactMoney(proceeds),
                            'discount': percent(
                              def.ventures!.sellDiscount,
                              decimals: 0,
                            ),
                          }),
                          action: tr('startups.sellConfirm'),
                        )) {
                          game.submit(
                            SellStartupStake(
                              game.player,
                              rival: id,
                              company: stake.owner == holdingOwner
                                  ? null
                                  : CompanyId(stake.owner),
                            ),
                          );
                        }
                      },
                      child: Text(
                        tr('startups.sellStake', {
                          'holder': game.ownerName(stake.owner),
                        }),
                      ),
                    ),
              ],
            ),
          ),
        if (open && round != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Hint(tr('startups.noBuyWhileRaising')),
          ),
      ],
    );
  }
}

/// Who may pay: the holding, then each active company of the player's.
List<int> _payers(SimulationController game) => [
  holdingOwner,
  for (final company in game.view.companies)
    if (company.status == CompanyStatus.active) company.id.index,
];

/// What [payer] has in cash.
Money _cashOf(SimulationController game, int payer) => payer == holdingOwner
    ? game.view.cash
    : game.view.companies
          .firstWhere((company) => company.id.index == payer)
          .cash;

/// Putting money into a start-up's open round: how much, from whom, and
/// the share it buys.
class InvestPage extends StatefulWidget {
  const InvestPage({super.key, required this.id});

  final SoftwareRivalId id;

  @override
  State<InvestPage> createState() => _InvestPageState();
}

class _InvestPageState extends State<InvestPage> {
  final _amount = TextEditingController();
  int _payer = holdingOwner;
  bool _sent = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final startup = game.view.softwareMarket?.startup(widget.id);
    final round = startup?.round;
    if (startup == null || round == null) {
      return Hint(tr('startups.roundGone'));
    }
    final payers = _payers(game);
    if (!payers.contains(_payer)) _payer = holdingOwner;
    final amount = parseMoney(_amount.text) ?? Money.zero;
    final cash = _cashOf(game, _payer);
    final share = round.money <= Money.zero
        ? Fx.zero
        : Fx.raw(
            (round.share.raw * (amount.cents / round.money.cents)).round(),
          );
    final valid =
        !_sent && amount > Money.zero && amount <= round.left && amount <= cash;
    return Section(
      title: tr('startups.investIn', {'name': startup.name}),
      children: [
        Line(
          tr('startups.roundRaising', {'series': seriesName(round.series)}),
          compactMoney(round.money),
        ),
        Line(tr('startups.left'), compactMoney(round.left)),
        Line(
          tr('startups.valuedAfter'),
          compactMoney(round.value + round.money),
        ),
        DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: _payer,
          decoration: InputDecoration(labelText: tr('stocks.paidBy')),
          items: [
            for (final payer in payers)
              DropdownMenuItem(
                value: payer,
                child: Text(game.ownerName(payer)),
              ),
          ],
          onChanged: (value) => setState(() => _payer = value ?? holdingOwner),
        ),
        Line(tr('stocks.itsCash'), compactMoney(cash)),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('startups.amount')),
          onChanged: (_) => setState(() {}),
        ),
        Line(tr('startups.buysShare'), percent(share), strong: true),
        Hint(tr('startups.investHint')),
        if (amount > round.left)
          Hint(tr('startups.moreThanLeft', {'left': compactMoney(round.left)})),
        if (amount > cash) Hint(tr('startups.notEnoughCash')),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: valid
              ? () {
                  game.submit(
                    InvestInStartup(
                      game.player,
                      rival: widget.id,
                      money: amount,
                      company: _payer == holdingOwner
                          ? null
                          : CompanyId(_payer),
                    ),
                  );
                  setState(() => _sent = true);
                }
              : null,
          child: Text(
            _sent ? tr('startups.invested') : tr('startups.investButton'),
          ),
        ),
      ],
    );
  }
}

/// Buying a start-up outright: what its holders accept, who pays, and what
/// becomes of it: taken into a software company of its field, or a
/// company of its own.
class BuyStartupPage extends StatefulWidget {
  const BuyStartupPage({super.key, required this.id});

  final SoftwareRivalId id;

  @override
  State<BuyStartupPage> createState() => _BuyStartupPageState();
}

class _BuyStartupPageState extends State<BuyStartupPage> {
  int _payer = holdingOwner;
  bool _sent = false;

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final startup = game.view.softwareMarket?.startup(widget.id);
    if (startup == null || startup.end != null) {
      return Hint(tr('startups.gone'));
    }
    final payers = _payers(game);
    if (!payers.contains(_payer)) _payer = holdingOwner;
    final cash = _cashOf(game, _payer);
    final yours = startup.stakes
        .where((stake) => stake.held && stake.owner == _payer)
        .fold(Fx.zero, (sum, stake) => sum + stake.share);
    final toPay = startup.asking - startup.asking.times(yours);
    final into = _payer == holdingOwner
        ? null
        : game.view.companies
              .firstWhere((company) => company.id.index == _payer)
              .software;
    final merges = into != null && into.running && into.field == startup.field;
    final ipAt = startup.worth.ip;
    final goodwill = startup.asking - startup.cash - ipAt;
    return Section(
      title: tr('startups.buyName', {'name': startup.name}),
      children: [
        Line(tr('startups.asking'), compactMoney(startup.asking), strong: true),
        Line(tr('startups.worth'), compactMoney(startup.worth.worth)),
        Line(tr('startups.itsCash'), compactMoney(startup.cash)),
        Line(tr('startups.itsIp'), compactMoney(ipAt)),
        Line(
          tr('startups.goodwill'),
          compactMoney(goodwill.isNegative ? Money.zero : goodwill),
        ),
        DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: _payer,
          decoration: InputDecoration(labelText: tr('stocks.paidBy')),
          items: [
            for (final payer in payers)
              DropdownMenuItem(
                value: payer,
                child: Text(game.ownerName(payer)),
              ),
          ],
          onChanged: (value) => setState(() => _payer = value ?? holdingOwner),
        ),
        Line(tr('stocks.itsCash'), compactMoney(cash)),
        if (yours > Fx.zero)
          Line(tr('startups.yoursBack'), compactMoney(startup.asking - toPay)),
        Hint(
          merges
              ? tr('startups.mergesInto', {'software': into.name})
              : _payer == holdingOwner
              ? tr('startups.ownCompany')
              : tr('startups.subsidiary', {'company': game.ownerName(_payer)}),
        ),
        if (cash < toPay) Hint(tr('startups.notEnoughCash')),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: !_sent && cash >= toPay
              ? () {
                  game.submit(
                    BuyStartup(
                      game.player,
                      rival: widget.id,
                      company: _payer == holdingOwner
                          ? null
                          : CompanyId(_payer),
                    ),
                  );
                  setState(() => _sent = true);
                }
              : null,
          child: Text(
            _sent
                ? tr('startups.buying')
                : tr('startups.buyFor', {
                    'price': compactMoney(startup.asking),
                  }),
          ),
        ),
      ],
    );
  }
}
