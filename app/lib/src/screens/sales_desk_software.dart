import 'package:engine/engine.dart';
import 'package:flutter/material.dart';

import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../visuals.dart';
import '../widgets.dart';
import 'exchange.dart' show sectorName;
import 'lab.dart' show points;

/// How many days before its end a contract is stamped for renewal.
const _renewalDays = 60;

/// The bids a seat a tender may be priced at, against its field's price.
final _bids = [
  for (final share in ['0.85', '0.90', '0.95', '1.00', '1.05', '1.10'])
    Fx.parse(share),
];

/// A business software company's sales desk, the owner's layout A: what
/// its contracts bring in, its contracts, its sales people's capacity and
/// its references; its field's open tenders, each opening a bid page; its
/// contracts, stamped as their renewal nears; and the tenders lately
/// closed, who won them and at what price.
class SoftwareSalesDesk extends StatelessWidget {
  const SoftwareSalesDesk({super.key, required this.id});

  final SoftwareId id;

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final found = game.softwareWith(id);
    if (found == null || !found.$2.running) return Hint(tr('software.gone'));
    final software = found.$2;
    final content = game.content;
    final ledger = Ledger.of(context);
    final today = game.today;
    final running = [
      for (final contract in software.contracts)
        if (!contract.ended) contract,
    ];
    final contracted = running.fold(
      Money.zero,
      (sum, contract) => sum + contract.monthly.timesInt(12),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: tr('software.salesDesk'),
          mark: ledger.software,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: StatTile(
                    icon: Icons.handshake_outlined,
                    label: tr('software.contractedYear'),
                    value: Text(compactMoney(contracted)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatTile(
                    icon: Icons.description_outlined,
                    label: tr('software.contracts'),
                    value: Text('${running.length}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: StatTile(
                    icon: Icons.groups_outlined,
                    label: tr('software.salesCapacity'),
                    value: Text(
                      tr('software.ofNeeded', {
                        'now': software.bidsOpen,
                        'needed': software.salesCapacity,
                      }),
                    ),
                    trend: tr('software.salesEdgeLine', {
                      'edge': percent(software.salesEdge, decimals: 0),
                    }),
                    color: software.salesCapacity == 0 ? ledger.loss : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: StatTile(
                    icon: Icons.verified_outlined,
                    label: tr('software.references'),
                    value: Text(compactMoney(software.references)),
                  ),
                ),
              ],
            ),
            if (software.salesCapacity == 0) Hint(tr('software.noSales')),
            Hint(tr('software.salesHint')),
          ],
        ),
        Section(
          title: tr('software.openTenders'),
          children: [
            if (software.tenders.isEmpty) Hint(tr('software.noTenders')),
            for (final tender in software.tenders)
              _TenderRow(
                tender: tender,
                software: software,
                sector: sectorName(content, tender.buyer.sector),
              ),
          ],
        ),
        Section(
          title: tr('software.contractsTitle'),
          children: [
            if (software.contracts.isEmpty) Hint(tr('software.noContracts')),
            for (final contract in software.contracts)
              Row(
                children: [
                  Expanded(
                    child: Line(
                      contract.buyer.name,
                      tr('software.contractLine', {
                        'price': money(contract.price),
                        'seats': compactCount(contract.seats),
                      }),
                      hint: contract.ended
                          ? tr('software.contractEnded', {
                              'date': shortDate(contract.ends),
                            })
                          : tr('software.contractEnds', {
                              'date': shortDate(contract.ends),
                              'renewals': contract.renewals,
                            }),
                    ),
                  ),
                  if (!contract.ended &&
                      contract.ends.number - today.number <= _renewalDays) ...[
                    const SizedBox(width: 8),
                    Stamp(tr('software.renewalStamp')),
                  ],
                ],
              ),
          ],
        ),
        Section(
          title: tr('software.recentResults'),
          children: [
            if (software.results.isEmpty) Hint(tr('software.noResults')),
            for (final result in software.results.take(12))
              Line(
                result.buyer.name,
                switch (result.status) {
                  SoftwareTenderStatus.won => tr('software.resultWon', {
                    'price': money(result.winningPrice ?? Money.zero),
                  }),
                  SoftwareTenderStatus.lapsed => tr('software.resultLapsed'),
                  _ => tr('software.resultLost', {
                    'winner': result.winner ?? '',
                    'price': money(result.winningPrice ?? Money.zero),
                  }),
                },
                hint: tr('software.resultHint', {
                  'seats': compactCount(result.seats),
                  'date': shortDate(result.closes),
                  'bid': result.bidSoftware == software.id
                      ? tr('software.resultYourBid', {
                          'price': money(result.bidPrice ?? Money.zero),
                        })
                      : '',
                }),
                color: result.status == SoftwareTenderStatus.won
                    ? ledger.gain
                    : null,
              ),
          ],
        ),
      ],
    );
  }
}

/// An open tender on the sales desk: the buyer, what it asks, and its bid
/// or a way to one.
class _TenderRow extends StatelessWidget {
  const _TenderRow({
    required this.tender,
    required this.software,
    required this.sector,
  });

  final SoftwareTenderView tender;
  final SoftwareView software;
  final String sector;

  @override
  Widget build(BuildContext context) {
    final mine = tender.bidSoftware == software.id;
    final below = software.lead < tender.floor;
    final short = software.references < tender.references;
    return Row(
      children: [
        Expanded(
          child: Line(
            [
              tender.buyer.name,
              if (tender.renewal) tr('software.renewalTag'),
            ].join(' · '),
            tr('software.tenderSeats', {'seats': compactCount(tender.seats)}),
            hint: tr('software.tenderLine', {
              'sector': sector,
              'floor': points(tender.floor),
              'years': tender.months ~/ 12,
              'date': shortDate(tender.closes),
            }),
          ),
        ),
        const SizedBox(width: 8),
        if (mine)
          TextButton(
            onPressed: () => _openBid(context, tender),
            child: Text(money(tender.bidPrice ?? Money.zero)),
          )
        else if (below)
          Stamp(tr('software.belowFloorStamp'))
        else if (short)
          Stamp(tr('software.referencesStamp'))
        else
          TextButton(
            onPressed: () => _openBid(context, tender),
            child: Text(tr('software.bid')),
          ),
      ],
    );
  }

  void _openBid(BuildContext context, SoftwareTenderView tender) =>
      context.openPage(
        tender.buyer.name,
        (_) => [SoftwareBidPage(id: software.id, tender: tender.number)],
      );
}

/// A bid for a company's tender: what it asks against the product, the
/// field's price and what tenders were lately won at, a price a seat, and
/// what the bid would bring in.
class SoftwareBidPage extends StatefulWidget {
  const SoftwareBidPage({super.key, required this.id, required this.tender});

  final SoftwareId id;
  final int tender;

  @override
  State<SoftwareBidPage> createState() => _SoftwareBidPageState();
}

class _SoftwareBidPageState extends State<SoftwareBidPage> {
  Money? _price;

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final found = game.softwareWith(widget.id);
    if (found == null || !found.$2.running) return Hint(tr('software.gone'));
    final software = found.$2;
    final tender = software.tenders
        .where((t) => t.number == widget.tender)
        .firstOrNull;
    if (tender == null) return Hint(tr('software.tenderGone'));
    final ledger = Ledger.of(context);
    final content = game.content;
    final mine = tender.bidSoftware == software.id;
    final price =
        _price ?? tender.bidPrice ?? tender.reference.times(Fx.parse('0.95'));
    final year = price.timesInt(tender.seats * 12);
    final won = [for (final result in software.results) ?result.winningPrice]
      ..sort((a, b) => a.cents.compareTo(b.cents));
    final below = software.lead < tender.floor;
    final short = software.references < tender.references;
    final full = !mine && software.bidsOpen >= software.salesCapacity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Section(
          title: tr('software.theTender'),
          mark: ledger.software,
          children: [
            Line(
              tr('software.buyer'),
              tender.buyer.name,
              hint: sectorName(content, tender.buyer.sector),
            ),
            Line(tr('software.seats'), compactCount(tender.seats)),
            Line(
              tr('software.term'),
              tr('software.termYears', {'count': tender.months ~/ 12}),
            ),
            _Check(
              label: tr('software.floor'),
              value: tr('software.floorAgainst', {
                'floor': points(tender.floor),
                'lead': points(software.lead),
              }),
              met: !below,
            ),
            if (tender.references > Money.zero)
              _Check(
                label: tr('software.referencesNeeded'),
                value: tr('software.ofNeeded', {
                  'now': compactMoney(software.references),
                  'needed': compactMoney(tender.references),
                }),
                met: !short,
              ),
            Line(tr('software.closes'), shortDate(tender.closes)),
            Line(tr('software.fieldPrice'), money(tender.reference)),
            if (won.isNotEmpty)
              Line(
                tr('software.wonAt'),
                tr('software.wonAtValue', {
                  'low': money(won.first),
                  'median': money(won[won.length ~/ 2]),
                  'high': money(won.last),
                }),
              ),
            Hint(tr('software.weighHint')),
          ],
        ),
        Section(
          title: tr('software.yourBid'),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final share in _bids)
                  ChoiceChip(
                    label: Text(money(tender.reference.times(share))),
                    selected: price == tender.reference.times(share),
                    onSelected: (_) =>
                        setState(() => _price = tender.reference.times(share)),
                  ),
                ActionChip(
                  label: Text(tr('software.otherPrice')),
                  onPressed: () async {
                    final chosen = await askAmount(
                      context,
                      title: tr('software.yourBid'),
                      initial: price,
                    );
                    if (chosen != null) setState(() => _price = chosen);
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Line(tr('software.bidSeat'), money(price), strong: true),
            Line(tr('software.bidYear'), compactMoney(year)),
            Line(
              tr('software.bidServing'),
              compactMoney(-year.times(software.serving)),
            ),
            Line(
              tr('software.salesEdge'),
              percent(software.salesEdge, decimals: 0),
            ),
            if (full) Hint(tr('software.noSalesRoom')),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton(
                  onPressed: below || short || full
                      ? null
                      : () => game.submit(
                          BidSoftwareTender(
                            game.player,
                            software: software.id,
                            tender: tender.number,
                            price: price,
                          ),
                        ),
                  child: Text(
                    mine ? tr('software.changeBid') : tr('software.placeBid'),
                  ),
                ),
                if (mine) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => game.submit(
                      WithdrawSoftwareBid(
                        game.player,
                        software: software.id,
                        tender: tender.number,
                      ),
                    ),
                    child: Text(tr('software.withdrawBid')),
                  ),
                ],
              ],
            ),
            if (mine)
              Hint(
                tr('software.bidStands', {
                  'price': money(tender.bidPrice ?? Money.zero),
                  'date': shortDate(tender.closes),
                }),
              ),
          ],
        ),
      ],
    );
  }
}

/// A line of what a tender asks, stamped until the product meets it.
class _Check extends StatelessWidget {
  const _Check({required this.label, required this.value, required this.met});

  final String label;
  final String value;
  final bool met;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Line(label, value)),
      const SizedBox(width: 8),
      met
          ? Stamp(tr('software.met'), color: Ledger.of(context).gain)
          : Stamp(tr('software.notYet')),
    ],
  );
}
