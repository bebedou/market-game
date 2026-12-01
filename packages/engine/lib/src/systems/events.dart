import '../accounting/ledger.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';

/// Something notable that happened during a step without a journal entry of
/// its own.
sealed class TickEvent {
  const TickEvent();
}

enum RefusalReason { storageFull, notListed }

/// Delivered units the store couldn't take. They go back to the supplier and
/// aren't invoiced.
final class DeliveryRefused extends TickEvent {
  const DeliveryRefused({
    required this.order,
    required this.store,
    required this.product,
    required this.units,
    required this.reason,
  });

  final int order;
  final StoreId store;
  final ProductId product;
  final int units;
  final RefusalReason reason;
}

/// A bill that is due but couldn't be paid for lack of cash. Payment is
/// retried every day until the company pays or is liquidated.
final class PaymentOverdue extends TickEvent {
  const PaymentOverdue({
    required this.company,
    required this.creditor,
    required this.reason,
    required this.amount,
    required this.due,
  });

  final CompanyId company;
  final PartyRef creditor;
  final EntryReason reason;
  final Money amount;
  final Day due;
}

/// A market's yearly census: [households] counted, against [previous] at
/// the last one.
final class CensusTaken extends TickEvent {
  const CensusTaken({
    required this.market,
    required this.households,
    required this.previous,
  });

  final MarketId market;
  final int households;
  final int previous;
}

/// A company wound up for unpaid bills. Of the [owed] total, creditors were
/// [paid] from its cash, guarantors paid [guaranteed], and [writtenOff] was
/// lost.
final class CompanyLiquidated extends TickEvent {
  const CompanyLiquidated({
    required this.company,
    required this.owner,
    required this.owed,
    required this.paid,
    required this.guaranteed,
    required this.writtenOff,
  });

  final CompanyId company;
  final PersonId owner;
  final Money owed;
  final Money paid;
  final Money guaranteed;
  final Money writtenOff;
}

/// A store sold by a company being wound up, to [buyer].
final class StoreSold extends TickEvent {
  const StoreSold({
    required this.store,
    required this.seller,
    required this.buyer,
  });

  final StoreId store;
  final CompanyId seller;
  final CompanyId buyer;
}

/// A store of [company], run by its director, that now runs by formula as
/// one of its shops of its kind in [region] (an index into the national
/// table's regions of [country]): its stock sold at cost, its site free.
final class StoreAbsorbed extends TickEvent {
  const StoreAbsorbed({
    required this.store,
    required this.company,
    required this.country,
    required this.region,
  });

  final StoreId store;
  final CompanyId company;
  final CountryId country;
  final int region;
}

/// A factory's lab launched [product]'s next [generation]: it gained
/// [gain] in quality, which leaves it [lead] over the market's standard,
/// and its materials now cost [saving] less than at the start.
final class GenerationLaunched extends TickEvent {
  const GenerationLaunched({
    required this.factory,
    required this.company,
    required this.product,
    required this.generation,
    required this.gain,
    required this.lead,
    required this.saving,
  });

  final FactoryId factory;
  final CompanyId company;
  final ProductId product;
  final int generation;
  final Fx gain;
  final Fx lead;
  final Fx saving;
}

/// A software company's first version went on sale.
final class SoftwareLaunched extends TickEvent {
  const SoftwareLaunched({required this.software, required this.company});

  final SoftwareId software;
  final CompanyId company;
}

/// A rival offered to buy a software company whole.
final class SoftwareOfferMade extends TickEvent {
  const SoftwareOfferMade({
    required this.software,
    required this.company,
    required this.rival,
    required this.price,
  });

  final SoftwareId software;
  final CompanyId company;
  final SoftwareRivalId rival;
  final Money price;
}

/// A rival that started up put its first version on sale.
final class RivalLaunched extends TickEvent {
  const RivalLaunched({required this.rival});

  final SoftwareRivalId rival;
}

/// A start-up opened a round, for [money] at [value] before it.
final class StartupRoundOpened extends TickEvent {
  const StartupRoundOpened({
    required this.rival,
    required this.series,
    required this.money,
    required this.value,
  });

  final SoftwareRivalId rival;
  final int series;
  final Money money;
  final Money value;
}

/// A start-up's round closed: the player's stakes in it were diluted, and
/// any money of theirs in it bought its share.
final class StartupRoundClosed extends TickEvent {
  const StartupRoundClosed({required this.rival, required this.series});

  final SoftwareRivalId rival;
  final int series;
}

/// A start-up ran out of cash with no one to fund it: its people went back
/// on the market, and stakes in it were written off.
final class StartupFolded extends TickEvent {
  const StartupFolded({required this.rival, required this.held});

  final SoftwareRivalId rival;

  /// Whether the player held a stake in it.
  final bool held;
}

/// Its field's leading named rival bought a start-up, for [price]; the
/// player's stakes in it were paid [proceeds].
final class StartupSold extends TickEvent {
  const StartupSold({
    required this.rival,
    required this.buyer,
    required this.price,
    required this.proceeds,
  });

  final SoftwareRivalId rival;
  final SoftwareRivalId buyer;
  final Money price;
  final Money proceeds;
}

/// A rival asked to license an IP of the player's software.
final class LicenceOffered extends TickEvent {
  const LicenceOffered({required this.number, required this.software});

  final int number;
  final SoftwareId software;
}

/// A licence of the player's ran its term.
final class LicenceEnded extends TickEvent {
  const LicenceEnded({required this.number, required this.software});

  final int number;
  final SoftwareId software;
}

/// A chain opened a tender for a product the player's factories make.
final class TenderOpened extends TickEvent {
  const TenderOpened({required this.number});

  final int number;
}

/// A tender the player bid on closed, won or lost.
final class TenderClosed extends TickEvent {
  const TenderClosed({required this.number, required this.won});

  final int number;
  final bool won;
}

/// Listed company [stock] changed its management.
final class ManagementChanged extends TickEvent {
  const ManagementChanged({required this.stock});

  final int stock;
}

/// Listed company [stock] left its exchange: bought whole, or [failed];
/// [held] if the player had shares in it.
final class StockDelisted extends TickEvent {
  const StockDelisted({
    required this.stock,
    required this.failed,
    required this.held,
  });

  final int stock;
  final bool failed;
  final bool held;
}

/// The player's stake in listed company [stock] crossed a multiple of 5%
/// and was made public: it is now over [percent] if [up], else under it.
final class StakeCrossed extends TickEvent {
  const StakeCrossed({
    required this.stock,
    required this.percent,
    required this.up,
  });

  final int stock;
  final int percent;
  final bool up;
}

/// Raider [raider]'s stake in listed company [stock] crossed a multiple of
/// 5% and was made public: it is now over [percent] if [up], else under it.
final class RaiderStake extends TickEvent {
  const RaiderStake({
    required this.raider,
    required this.stock,
    required this.percent,
    required this.up,
  });

  final int raider;
  final int stock;
  final int percent;
  final bool up;
}

/// Bid [number] for a listed company opened.
final class BidOpened extends TickEvent {
  const BidOpened({required this.number});

  final int number;
}

/// Bid [number] closed: [won], or lost or lapsed.
final class BidClosed extends TickEvent {
  const BidClosed({required this.number, required this.won});

  final int number;
  final bool won;
}

/// The bank sold the shares of [stock] that secured a loan of the player's
/// holding it couldn't pay.
final class ShareLoanCalled extends TickEvent {
  const ShareLoanCalled({required this.stock});

  final int stock;
}

/// The player received [amount] of dividends, before tax.
final class DividendsReceived extends TickEvent {
  const DividendsReceived({required this.amount});

  final Money amount;
}

/// A chain built a plant of its own, now [producer] in the world's list.
final class ChainPlantBuilt extends TickEvent {
  const ChainPlantBuilt({required this.producer});

  final int producer;
}

/// A chain asked for a cut in a contract's price.
final class ContractCutAsked extends TickEvent {
  const ContractCutAsked({required this.number});

  final int number;
}

/// A chain put the rest of a contract out to tender, its request for a
/// cut unanswered or turned down.
final class ContractRetendered extends TickEvent {
  const ContractRetendered({required this.number});

  final int number;
}

/// A rival that started up gave up, its customers gone elsewhere.
final class RivalFolded extends TickEvent {
  const RivalFolded({required this.rival});

  final SoftwareRivalId rival;
}

/// A software company's numbers earned it its next stage.
final class SoftwareStageReached extends TickEvent {
  const SoftwareStageReached({
    required this.software,
    required this.company,
    required this.stage,
  });

  final SoftwareId software;
  final CompanyId company;

  /// Its place in `SoftwareStage`: a scale-up or a company.
  final int stage;
}

/// A software company's next generation passed the one in use, and its
/// product now sells it; the old one is written off.
final class SoftwareGenerationLaunched extends TickEvent {
  const SoftwareGenerationLaunched({
    required this.software,
    required this.company,
    required this.generation,
  });

  final SoftwareId software;
  final CompanyId company;
  final int generation;
}

/// A company opened a tender for business software.
final class SoftwareTenderOpened extends TickEvent {
  const SoftwareTenderOpened({required this.number});

  final int number;
}

/// A tender the player's software bid in closed, [won] or not.
final class SoftwareTenderClosed extends TickEvent {
  const SoftwareTenderClosed({required this.number, required this.won});

  final int number;
  final bool won;
}

/// A contract of the player's software came to its end and [renewed], or
/// ended: not renewed, or its software or buyer gone.
final class SoftwareContractEnded extends TickEvent {
  const SoftwareContractEnded({
    required this.number,
    required this.software,
    required this.renewed,
  });

  final int number;
  final SoftwareId software;
  final bool renewed;
}

/// A rival launched a new generation of its IP.
final class RivalRenewed extends TickEvent {
  const RivalRenewed({required this.rival, required this.generation});

  final SoftwareRivalId rival;
  final int generation;
}
