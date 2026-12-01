import '../accounting/ledger.dart';
import '../content/content_db.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../state/entities.dart';
import '../state/licences.dart';
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/startup_rules.dart';
import '../state/startups.dart';
import '../state/stocks.dart' show holdingOwner;
import '../state/talent.dart';
import '../state/world_state.dart';
import '../systems/licences.dart';
import '../systems/software.dart' show retireIp;
import '../systems/startups.dart';
import 'command.dart';
import 'refusal.dart';
import 'transfers.dart' show injectCapital;

/// The start-up [id] names, still open to invest in or buy, or why not.
(SoftwareRival?, Refusal?) _startup(
  WorldState world,
  ContentDb content,
  SoftwareRivalId id,
) {
  final market = world.softwareMarket;
  if (content.software?.ventures == null || market == null) {
    return (null, const Refusal('noStartups'));
  }
  if (id.index < 0 || id.index >= market.rivals.length) {
    return (null, const Refusal('unknownStartup'));
  }
  final rival = market.rivals[id.index];
  if (rival.venture == null) return (null, const Refusal('unknownStartup'));
  if (!ventureOpen(rival)) return (null, const Refusal('startupClosed'));
  return (rival, null);
}

/// Who acts for the actor: [company] of theirs, or their holding; its
/// owner number (see `holdingOwner`) and its party, or why not.
(int, LedgerParty?, Refusal?) _holder(
  WorldState world,
  PersonId actor,
  CompanyId? company,
) {
  if (company == null) {
    return (holdingOwner, world.persons[actor.index], null);
  }
  if (company.index < 0 || company.index >= world.companies.length) {
    return (0, null, const Refusal('unknownCompany'));
  }
  final held = world.companies[company.index];
  if (held.owner != actor) {
    return (0, null, const Refusal('notYourCompany'));
  }
  if (!held.isActive) return (0, null, const Refusal('companyLiquidated'));
  return (company.index, held, null);
}

Refusal _short(int owner) => Refusal(
  owner == holdingOwner ? 'notEnoughHoldingCash' : 'notEnoughCompanyCash',
);

Refusal? investInStartup(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  InvestInStartup command,
) {
  final (rival, error) = _startup(world, content, command.rival);
  if (rival == null) return error;
  if (command.actor != world.player) {
    return const Refusal('onlyThePlayerTrades');
  }
  final round = rival.venture!.round;
  if (round == null || round.closes < world.today) {
    return const Refusal('noRoundOpen');
  }
  if (command.money <= Money.zero) return const Refusal('amountNotPositive');
  if (command.money > round.left) {
    return Refusal('moreThanTheRound', amount: round.left);
  }
  final (owner, holder, problem) = _holder(
    world,
    command.actor,
    command.company,
  );
  if (holder == null) return problem;
  if (holder.accounts[AccountKind.cash] < command.money) return _short(owner);
  ledger.pay(
    payer: holder,
    payerAccount: AccountKind.investments,
    payee: world.elsewhere,
    payeeAccount: AccountKind.investments,
    amount: command.money,
    reason: EntryReason.ventureInvestment,
  );
  rival.venture!.cash += command.money;
  round.pledged.add((owner: owner, money: command.money));
  return null;
}

Refusal? sellStartupStake(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  SellStartupStake command,
) {
  final (rival, error) = _startup(world, content, command.rival);
  if (rival == null) return error;
  final (owner, holder, problem) = _holder(
    world,
    command.actor,
    command.company,
  );
  if (holder == null) return problem;
  final venture = rival.venture!;
  final stake = venture.stakeOf(owner);
  if (stake == null) return const Refusal('noStake');
  final round = venture.round;
  if (round == null) return const Refusal('noRoundToSellInto');
  // The round's investors take the stake at its price before the money,
  // less the discount; other investors' share is unchanged.
  final proceeds = round.value
      .times(stake.share)
      .times(Fx.one - content.software!.ventures!.sellDiscount);
  Startups.settleStake(world, content, ledger, stake, proceeds);
  return null;
}

Refusal? buyStartup(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BuyStartup command,
) {
  final (rival, error) = _startup(world, content, command.rival);
  if (rival == null) return error;
  final def = content.software!;
  final venture = rival.venture!;
  if (venture.round != null) return const Refusal('startupRaising');
  final (owner, holder, problem) = _holder(
    world,
    command.actor,
    command.company,
  );
  if (holder == null) return problem;
  final price = ventureAsking(world, content, def, rival);
  if (price <= Money.zero) return const Refusal('nothingToBuy');
  // The player's own stakes are bought out with everyone else's: what
  // comes back to the buyer counts towards the price.
  var back = Money.zero;
  for (final stake in venture.stakes) {
    if (!stake.held || stake.owner != owner) continue;
    final paid = price.times(stake.share);
    back += paid;
    // The holding pays tax on its gain at once.
    if (holder is Person && paid > stake.cost) {
      final taxes = content.taxesOf(world.residence(content, holder.id));
      if (taxes != null) back -= (paid - stake.cost).times(taxes.dividendRate);
    }
  }
  if (holder.accounts[AccountKind.cash] + back < price) return _short(owner);
  final market = world.softwareMarket!;
  final Software? into = switch (command.company) {
    final id? => softwareOf(world, id),
    null => null,
  };
  final merge = into != null && into.running && into.field == rival.field;
  for (final stake in venture.stakes) {
    if (stake.held) {
      Startups.settleStake(
        world,
        content,
        ledger,
        stake,
        price.times(stake.share),
      );
    }
  }
  final Company company;
  if (merge) {
    company = world.companies[into.company.index];
  } else {
    company = world.addCompany(rival.name, command.actor);
    if (holder is Company) company.parent = holder.id;
    injectCapital(ledger, holder, company, price);
  }
  // The company pays for all of it, and takes in its cash and its IP; the
  // rest of the price is goodwill.
  ledger.pay(
    payer: company,
    payerAccount: AccountKind.businessAssets,
    payee: world.elsewhere,
    payeeAccount: AccountKind.investments,
    amount: price,
    reason: EntryReason.startupPurchase,
  );
  final cash = venture.cash > Money.zero ? venture.cash : Money.zero;
  if (cash > Money.zero) {
    ledger.pay(
      payer: world.elsewhere,
      payerAccount: AccountKind.investments,
      payee: company,
      payeeAccount: AccountKind.businessAssets,
      amount: cash,
      reason: EntryReason.startupPurchase,
    );
  }
  final room = price - cash;
  final paidForIp = venture.ipBook < room
      ? venture.ipBook
      : room > Money.zero
      ? room
      : Money.zero;
  final people = venturePeople(world, rival.id);
  final ip = SoftwareIp(
    generation: rival.generation,
    level: rival.level,
    started: rival.ipSince,
    status: rival.selling ? IpStatus.inUse : IpStatus.building,
    launchedOn: rival.selling ? rival.ipSince : null,
  );
  final Software software;
  SoftwareIp? kept = ip;
  if (merge) {
    software = into;
    kept = _mergeInto(
      world,
      content,
      ledger,
      company,
      software,
      ip,
      rival,
      people,
    );
  } else {
    software = Software(
      id: SoftwareId(world.software.length),
      company: company.id,
      country: venture.country,
      name: rival.name,
      founded: rival.founded,
      level: rival.level,
      price: softwareReferencePrice(world, def, rival.field).times(rival.price),
      field: rival.field,
    );
    software
      ..status = rival.selling
          ? SoftwareStatus.selling
          : SoftwareStatus.building
      ..launchedOn = rival.launchedOn
      ..customers = rival.customers
      ..marketing = def.fields[rival.field].business
          ? Money.zero
          : venture.marketing
      ..stage = venture.stage
      ..stageSince = venture.stageSince;
    software.ips
      ..clear()
      ..add(ip);
    software.history.addAll(venture.history);
    software.rounds.addAll(venture.rounds);
    world.software.add(software);
    for (final person in people) {
      person
        ..rival = null
        ..software = software.id;
    }
  }
  if (kept != null && paidForIp > Money.zero) {
    kept.book = paidForIp;
    ledger.post(
      company,
      debit: AccountKind.intangibles,
      credit: AccountKind.businessAssets,
      amount: paidForIp,
      reason: EntryReason.startupPurchase,
    );
  }
  for (final contract in market.contracts) {
    if (contract.rival != rival.id) continue;
    contract
      ..rival = null
      ..software = software.id;
  }
  rival.customers = 0;
  Startups.end(
    world,
    content,
    ledger,
    market,
    rival,
    VentureEnd.bought,
    day: world.today,
    price: price,
  );
  return null;
}

/// Takes start-up [rival] into [software], of its field: its [people]
/// join as far as the team has room, the rest going back on the market;
/// its customers come over; and of the two products' IPs the further
/// ahead is kept, the other retired and written off. Returns the
/// start-up's [ip] as [software] keeps it, or null if it isn't kept.
SoftwareIp? _mergeInto(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  Company company,
  Software software,
  SoftwareIp ip,
  SoftwareRival rival,
  List<KeyPerson> people,
) {
  final def = content.software!;
  var room = def.maxPeople - softwarePeople(world, software.id).length;
  final sorted = [...people]..sort((a, b) => b.repute.compareTo(a.repute));
  for (final person in sorted) {
    person.rival = null;
    if (room > 0) {
      person.software = software.id;
      room--;
    } else {
      person
        ..status = KeyStatus.candidate
        ..since = world.today
        ..monthsWorked = 0;
    }
  }
  software.customers += rival.customers;
  // Not kept, what was paid for it is goodwill.
  if (ip.level <= software.level) return null;
  retireIp(ledger, company, software.current, AccountKind.writeOffs);
  final kept = SoftwareIp(
    generation:
        software.ips.fold(
          0,
          (most, i) => i.generation > most ? i.generation : most,
        ) +
        1,
    level: ip.level,
    started: ip.started,
    status: ip.status,
    launchedOn: ip.launchedOn,
  );
  software.ips.add(kept);
  if (kept.status == IpStatus.inUse &&
      software.status != SoftwareStatus.selling) {
    software
      ..status = SoftwareStatus.selling
      ..launchedOn = world.today;
  }
  return kept;
}

Refusal? answerLicence(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  AnswerLicence command,
) {
  final def = content.software;
  final market = world.softwareMarket;
  if (def?.licensing == null || market == null) {
    return const Refusal('noLicensing');
  }
  final i = command.licence;
  if (i < 0 || i >= market.licences.length) {
    return const Refusal('unknownLicence');
  }
  final licence = market.licences[i];
  final software = world.software[licence.software.index];
  final company = world.companies[software.company.index];
  if (company.owner != command.actor) {
    return const Refusal('notYourSoftware');
  }
  if (!licence.outward ||
      licence.status != LicenceStatus.offered ||
      licence.expires < world.today ||
      !software.running ||
      !company.isActive) {
    return const Refusal('licenceNotOffered');
  }
  final rival = market.rivals[licence.rival.index];
  switch (command.answer) {
    case LicenceAnswer.decline:
      licence.status = LicenceStatus.declined;
    case LicenceAnswer.license:
      licence
        ..status = LicenceStatus.running
        ..starts = world.today
        ..ends = world.today + def!.licensing!.years * 365;
      liftRival(def, rival, licence.level, world.today);
    case LicenceAnswer.sell:
      if (licence.price <= Money.zero) return const Refusal('ipInUse');
      ledger.pay(
        payer: world.elsewhere,
        payerAccount: AccountKind.spending,
        payee: company,
        payeeAccount: AccountKind.disposals,
        amount: licence.price,
        reason: EntryReason.ipSale,
      );
      licence
        ..status = LicenceStatus.sold
        ..paid = licence.price;
      liftRival(def!, rival, licence.level, world.today);
  }
  return null;
}

Refusal? licenseRivalIp(
  WorldState world,
  ContentDb content,
  LicenseRivalIp command,
) {
  final def = content.software;
  final licensing = def?.licensing;
  final market = world.softwareMarket;
  if (def == null || licensing == null || market == null) {
    return const Refusal('noLicensing');
  }
  final s = command.software.index;
  if (s < 0 || s >= world.software.length) {
    return const Refusal('unknownSoftware');
  }
  final software = world.software[s];
  final company = world.companies[software.company.index];
  if (company.owner != command.actor) return const Refusal('notYourSoftware');
  if (!software.running || !company.isActive) {
    return const Refusal('softwareClosed');
  }
  final r = command.rival.index;
  if (r < 0 || r >= market.rivals.length) return const Refusal('unknownRival');
  final rival = market.rivals[r];
  if (rival.rest ||
      rival.startup ||
      !rival.selling ||
      rival.field != software.field) {
    return const Refusal('rivalLicensesNothing');
  }
  final building = switch (software.status) {
    SoftwareStatus.building => software.current,
    _ => software.next,
  };
  if (building == null) return const Refusal('nothingBuilding');
  if (market.licences.any(
    (licence) =>
        !licence.outward && licence.running && licence.software == software.id,
  )) {
    return const Refusal('licenceRunning');
  }
  final level = rival.level - def.renewalStep - licensing.inGap;
  if (level <= building.level) return const Refusal('licenceGainsNothing');
  final royalty = licenceRoyalty(licensing, level - building.level);
  building.level = level;
  market.licences.add(
    SoftwareLicence(
      number: market.licences.length,
      outward: false,
      software: software.id,
      generation: rival.generation > 1 ? rival.generation - 1 : 1,
      rival: rival.id,
      royalty: royalty,
      price: Money.zero,
      level: level,
      offered: world.today,
      expires: world.today,
      status: LicenceStatus.running,
      starts: world.today,
      ends: world.today + licensing.inYears * 365,
    ),
  );
  return null;
}
