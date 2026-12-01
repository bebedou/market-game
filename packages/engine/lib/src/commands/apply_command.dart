import '../accounting/ledger.dart';
import '../content/content_db.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../state/brands.dart';
import '../state/buying_terms.dart';
import '../state/credit.dart';
import '../state/districts.dart';
import '../state/sleepers.dart';
import '../observation/outlook.dart' show usualStrategy;
import '../state/director.dart';
import '../state/entities.dart';
import '../state/factories.dart';
import '../systems/national.dart';
import '../countries/country_economy.dart';
import '../countries/shop_bridge.dart' show formatTrades;
import '../state/factory.dart';
import '../state/fixed_assets.dart';
import '../state/labs.dart';
import '../state/talent.dart';
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/software_tenders.dart';
import '../systems/software.dart' show closeSoftware;
import '../state/national_value.dart';
import '../state/orders.dart';
import '../state/store.dart';
import '../observation/research.dart';
import '../state/valuation.dart';
import '../state/world_state.dart';
import '../systems/closure.dart';
import 'command.dart';
import 'refusal.dart';
import 'stock_trades.dart';
import '../systems/stocks.dart' show ownListing;
import '../state/businesses.dart';
import '../state/stocks.dart' show Holding;
import 'transfers.dart';
import 'ventures.dart';
import '../state/factory_sales.dart';
import '../systems/factory_sales.dart'
    show breakContract, mostAccepted, retender;

part 'restructuring.dart';

/// Validates and applies [command]. Returns null when it was applied, or the
/// reason it was rejected. The rules are the same for every actor.
Refusal? applyCommand(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  Command command,
) {
  if (!_inRange(command.actor.index, world.persons.length)) {
    return const Refusal('unknownActor');
  }
  return switch (command) {
    // Done when it was submitted: see [Simulation.submit].
    WakeNeighbourhood() => null,
    SetPrice() => _setPrice(world, content, command),
    PlaceOrder() => _placeOrder(world, content, command),
    ListProduct() => _listProduct(world, content, command),
    DelistProduct() => _delistProduct(world, content, ledger, command),
    InjectCapital() => _injectCapital(world, ledger, command),
    PayDividend() => _payDividend(world, content, ledger, command),
    TakeLoan() => _takeLoan(world, content, ledger, command),
    RepayLoan() => _repayLoan(world, ledger, command),
    OpenStore() => _openStore(world, content, ledger, command),
    // Done when it was submitted too, as there's nothing to wait for.
    CreateBrand() => _createBrand(world, content, command),
    OpenInDistrict() => _openInDistrict(world, content, ledger, command),
    BuyInDistrict() => _buyInDistrict(world, content, ledger, command),
    CloseStore() => _closeStore(world, ledger, command),
    SetStaffing() => _setStaffing(world, content, command),
    BuyResearch() => _buyResearch(world, content, ledger, command),
    HireManager() => _hireManager(world, content, command),
    FireManager() => _fireManager(world, command),
    RenameStore() => _renameStore(world, command),
    RenameCompany() => _renameCompany(world, command),
    SetCushion() => _setCushion(world, command),
    HireDirector() => _hireDirector(world, content, command),
    FireDirector() => _fireDirector(world, command),
    SetMarketing() => _setMarketing(world, command),
    BuyStore() => _buyStore(world, content, ledger, command),
    SellStore() => _sellStore(world, content, ledger, command),
    BuyCompany() => _buyCompany(world, content, ledger, command),
    BuildFactory() => _buildFactory(world, content, ledger, command),
    SetFactoryShifts() => _setFactoryShifts(world, content, command),
    SetFactoryTerms() => _setFactoryTerms(world, content, command),
    CloseFactory() => _closeFactory(world, content, ledger, command),
    OrderFromFactory() => _orderFromFactory(world, content, command),
    SetLab() => _setLab(world, content, command),
    HireKeyPerson() => _hireKeyPerson(world, content, command),
    DismissKeyPerson() => _dismissKeyPerson(world, command),
    ClearStock() => _clearStock(world, content, ledger, command),
    OpenNational() => _openNational(world, content, ledger, command),
    BuyNationalChain() => _buyNationalChain(world, content, ledger, command),
    SellNational() => _sellNational(world, content, ledger, command),
    AcceptNationalOffer() => _acceptOffer(world, content, ledger, command),
    DeclineNationalOffer() => _declineOffer(world, content, command),
    StartSoftware() => _startSoftware(world, content, ledger, command),
    EnlargeFactory() => _enlargeFactory(world, content, ledger, command),
    BidTender() => _bidTender(world, content, command),
    BreakContract() => _breakContract(world, content, ledger, command),
    AnswerContract() => _answerContract(world, content, command),
    AskPrice() => _askPrice(world, content, command),
    BuyShares() => buyShares(world, content, ledger, command),
    SellShares() => sellShares(world, content, ledger, command),
    BidForCompany() => bidForCompany(world, content, command),
    AnswerBid() => answerBid(world, command),
    RunListed() => runListed(world, content, command),
    BuyRival() => buyRival(world, content, command),
    SellControlled() => sellControlled(world, content, command),
    ListCompany() => listCompany(world, content, ledger, command),
    FoundCompany() => _foundCompany(world, ledger, command),
    MoveBusiness() => _moveBusiness(world, content, ledger, command),
    MoveCompany() => _moveCompany(world, content, ledger, command),
    MergeCompany() => _mergeCompany(world, content, ledger, command),
    SellBusiness() => _sellBusiness(world, content, ledger, command),
    SellCompany() => _sellCompany(world, content, ledger, command),
    RenameHolding() => _renameHolding(world, command),
    SetSoftwarePrice() => _setSoftwarePrice(world, content, command),
    SetSoftwareMarketing() => _setSoftwareMarketing(world, content, command),
    HireSoftwarePerson() => _hireSoftwarePerson(world, content, command),
    RaiseRound() => _raiseRound(world, content, ledger, command),
    AcceptSoftwareOffer() => _acceptSoftwareOffer(
      world,
      content,
      ledger,
      command,
    ),
    DeclineSoftwareOffer() => _declineSoftwareOffer(world, content, command),
    ShutDownSoftware() => _shutDownSoftware(world, content, ledger, command),
    StartGeneration() => _startGeneration(world, content, command),
    BidSoftwareTender() => _bidSoftwareTender(world, content, command),
    WithdrawSoftwareBid() => _withdrawSoftwareBid(world, command),
    InvestInStartup() => investInStartup(world, content, ledger, command),
    SellStartupStake() => sellStartupStake(world, content, ledger, command),
    BuyStartup() => buyStartup(world, content, ledger, command),
    AnswerLicence() => answerLicence(world, content, ledger, command),
    LicenseRivalIp() => licenseRivalIp(world, content, command),
    SetGenerationEffort() => _setGenerationEffort(world, content, command),
  };
}

/// The longest name a store or company may have.
const maxNameLength = 32;

/// Why [name] can't be a store or company name, or null if it can.
Refusal? _nameProblem(String name) =>
    name.trim() != name || name.isEmpty || name.length > maxNameLength
    ? const Refusal('nameRule', count: maxNameLength)
    : null;

Refusal? _renameStore(WorldState world, RenameStore command) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  final problem = _nameProblem(command.name);
  if (problem != null) return problem;
  if (store.brand != null) return const Refusal('brandedStoreName');
  store.name = command.name;
  return null;
}

Refusal? _createBrand(
  WorldState world,
  ContentDb content,
  CreateBrand command,
) {
  final name = command.name.trim();
  final problem = _nameProblem(name);
  if (problem != null) return problem;
  if (!_inRange(command.format.index, content.formats.length)) {
    return const Refusal('unknownFormat');
  }
  if (brandNameTaken(world, name)) return const Refusal('brandNameTaken');
  // The actor's shops of that type take its name now, the first one too: a
  // company's own name is its holding's, not a shop sign.
  joinBrand(
    world,
    content,
    addBrand(world, name, command.format, command.actor),
  );
  return null;
}

/// The district run by formula in [row], if it still sleeps.
SleepingNeighbourhood? _sleeper(WorldState world, int row) {
  for (final sleeper in world.sleepers) {
    if (sleeper.row == row) return sleeper;
  }
  return null;
}

Refusal? _openInDistrict(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  OpenInDistrict command,
) {
  // The player's shop wakes the district (see WakeNeighbourhood), unless
  // a director opens it for one of their companies.
  if (command.actor == world.player && !_directed(world, command.company)) {
    return const Refusal('wakeToOpen');
  }
  final sleeper = _sleeper(world, command.row);
  if (sleeper == null) return const Refusal('unknownDistrict');
  final sites = sitesOf(world, content, sleeper);
  if (!_inRange(command.site, sites.length)) {
    return const Refusal('unknownSite');
  }
  if (sleeper.shops.any((shop) => shop.site == command.site)) {
    return const Refusal('siteTaken');
  }
  if (!_inRange(command.format.index, content.formats.length)) {
    return const Refusal('unknownFormat');
  }
  final format = content.formats[command.format.index];
  final site = sites[command.site];
  if (command.capital.isNegative) return const Refusal('capitalNegative');
  final person = world.persons[command.actor.index];
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final row = content.neighbourhoods[sleeper.row];
  if (_ceilingFor(
        world,
        content,
        company.owner,
        row.country,
        row.region,
        format.id,
      )
      case final refusal?) {
    return refusal;
  }
  final (holder, short) = _capitalFrom(world, person, company, command.capital);
  if (short != null) return short;
  final cost = site.openingCost
      .times(format.fitOutAt(site.area))
      .times(
        world.macroOf(content.neighbourhoods[sleeper.row].country).priceIndex,
      );
  if (company.accounts[AccountKind.cash] + command.capital < cost) {
    return Refusal('cannotPayOpening', amount: cost);
  }
  if (command.capital > Money.zero) {
    injectCapital(ledger, holder, company, command.capital);
  }
  invest(
    ledger,
    company,
    payee: world.elsewhere,
    payeeAccount: AccountKind.revenue,
    amount: cost,
  );
  final brand = aiBrand(world, content, command.actor, format.id, company.name);
  final month = monthsSinceStart(content, world.today);
  sleeper.shops.add(
    SleepingShop(
      site: site.number,
      format: format.id,
      strategy: _chainStrategy(content, command.actor, format, company),
      name: districtShopName(content, sleeper, brand, site),
      owner: person.name,
      area: site.area,
      cash: Money.zero,
      ownerCash: Money.zero,
      openedMonth: month,
      company: company.id,
      brand: brand.id,
      fittings: cost > Money.zero ? cost : Money.zero,
    ),
  );
  sleeper.opened++;
  return null;
}

/// Whether [company] is one with a director.
bool _directed(WorldState world, CompanyId company) =>
    _inRange(company.index, world.companies.length) &&
    world.companies[company.index].director != null;

/// How [actor] runs a shop of [format] for [company]: as its director's
/// strategy has it, or else the actor's, if either is for that trade, or
/// else as the trade's usual one does.
StrategyId _chainStrategy(
  ContentDb content,
  PersonId actor,
  FormatDef format,
  Company company,
) {
  if (company.director case final director?) {
    final strategy = content.strategies[director.strategy.index];
    if (content.formatChannels[strategy.format.index] ==
        content.formatChannels[format.id.index]) {
      return director.strategy;
    }
  }
  if (actor.index < content.persons.length) {
    if (content.persons[actor.index].strategy case final id?) {
      final strategy = content.strategies[id.index];
      if (content.formatChannels[strategy.format.index] ==
          content.formatChannels[format.id.index]) {
        return id;
      }
    }
  }
  return usualStrategy(content, format).id;
}

Refusal? _buyInDistrict(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BuyInDistrict command,
) {
  if (content.acquisitions == null) return _nothingForSale;
  if (command.actor == world.player && !_directed(world, command.company)) {
    return const Refusal('wakeToOpen');
  }
  final sleeper = _sleeper(world, command.row);
  if (sleeper == null) return const Refusal('unknownDistrict');
  final shop = sleeper.shops
      .where((shop) => shop.site == command.site)
      .firstOrNull;
  if (shop == null) return const Refusal('unknownStore');
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final seller = switch (shop.company) {
    final id? => world.companies[id.index],
    null => null,
  };
  if (seller?.owner == command.actor) return const Refusal('alreadyOwnStore');
  final row = content.neighbourhoods[sleeper.row];
  if (_ceilingFor(
        world,
        content,
        company.owner,
        row.country,
        row.region,
        shop.format,
      )
      case final refusal?) {
    return refusal;
  }
  final month = monthsSinceStart(content, world.today);
  if (shop.acquiredMonth == month) return const Refusal('justChangedHands');
  final sites = sitesOf(world, content, sleeper);
  final value = valueSleepingShop(
    world,
    content,
    sites[shop.site],
    shop,
    month,
    country: content.neighbourhoods[sleeper.row].country,
  )!;
  if (company.accounts[AccountKind.cash] < value.price) {
    return Refusal('cannotPayPrice', amount: value.price);
  }
  // A shopkeeper of the district's own takes the money with them.
  ledger.pay(
    payer: company,
    payerAccount: AccountKind.businessAssets,
    payee: seller ?? world.elsewhere,
    payeeAccount: seller != null ? AccountKind.disposals : AccountKind.revenue,
    amount: value.price,
    reason: EntryReason.storeSale,
  );
  // Its fittings change books: the buyer carries them at what they are
  // worn to, out of the price.
  if (seller != null) sellFixed(ledger, seller, shop.fittings);
  final fittings = value.fittings < value.price ? value.fittings : value.price;
  carryFixed(ledger, company, fittings);
  final brand = aiBrand(
    world,
    content,
    command.actor,
    shop.format,
    company.name,
  );
  shop
    ..fittings = fittings > Money.zero ? fittings : Money.zero
    ..company = company.id
    ..brand = brand.id
    ..name = districtShopName(
      content,
      sleeper,
      brand,
      sites[shop.site],
      except: shop,
    )
    ..cash = Money.zero
    ..ownerCash = Money.zero
    ..acquiredMonth = month;
  return null;
}

/// The brand [id] of [actor]'s, for a shop of [format], or why not.
(Brand?, Refusal?) _actorsBrand(
  WorldState world,
  PersonId actor,
  BrandId? id,
  FormatId format,
) {
  if (id == null) return (null, null);
  if (!_inRange(id.index, world.brands.length)) {
    return (null, const Refusal('unknownBrand'));
  }
  final brand = world.brands[id.index];
  if (brand.owner != actor) return (null, const Refusal('brandNotYours'));
  if (brand.format != format) {
    return (null, Refusal('brandWrongFormat', format: brand.format));
  }
  return (brand, null);
}

Refusal? _renameCompany(WorldState world, RenameCompany command) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final problem = _nameProblem(command.name);
  if (problem != null) return problem;
  company.name = command.name;
  return null;
}

Refusal? _renameHolding(WorldState world, RenameHolding command) {
  if (command.actor != world.player) return const Refusal('notYourCompany');
  final problem = _nameProblem(command.name);
  if (problem != null) return problem;
  world.holdingName = command.name;
  return null;
}

Refusal? _setCushion(WorldState world, SetCushion command) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  if (command.days < 0 || command.days > maxCushionDays) {
    return const Refusal('cushionRange', count: maxCushionDays);
  }
  company.cushionDays = command.days;
  return null;
}

Refusal? _hireDirector(
  WorldState world,
  ContentDb content,
  HireDirector command,
) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  // A software company has a boss only with a brief of goals: one who
  // runs it, not its shops.
  if (holdsSoftware(world, company.id) && command.goals.isEmpty) {
    return const Refusal('softwareOnly');
  }
  final directors = content.directors;
  if (directors == null) return const Refusal('noDirectors');
  if (!_inRange(command.grade.index, directors.grades.length)) {
    return const Refusal('unknownDirectorGrade');
  }
  if (!_inRange(command.strategy.index, content.strategies.length)) {
    return const Refusal('unknownStrategy');
  }
  if (!_inRange(command.managerGrade.index, content.managers.grades.length)) {
    return const Refusal('unknownManagerGrade');
  }
  if (command.nationalRate.isNegative ||
      command.nationalRate > maxNationalRate) {
    return Refusal('nationalRateRange', count: maxNationalRate.raw ~/ 100);
  }
  final table = content.national;
  for (final key in command.nationalRegions) {
    if (table == null ||
        !table.countries.any((c) => c.regions.any((r) => r.key == key))) {
      return const Refusal('unknownRegion');
    }
  }
  final person = command.person;
  if (person != null &&
      !_inRange(person.character, directors.characters.length)) {
    return const Refusal('unknownCharacter');
  }
  final current = company.director;
  // The same person at the same grade keeps their date and record.
  final staying =
      current != null &&
          current.grade == command.grade &&
          samePerson(current.person, person)
      ? current
      : null;
  company.director = Director(
    grade: command.grade,
    strategy: command.strategy,
    managerGrade: command.managerGrade,
    growth: command.growth,
    payout: command.payout,
    borrows: command.borrows,
    nationalRate: command.nationalRate,
    nationalAuto: command.nationalAuto,
    nationalRegions: List.unmodifiable(command.nationalRegions),
    hiredOn: staying?.hiredOn ?? world.today,
    person: person,
    record:
        staying?.record ??
        DirectorRecord(shopsAtHire: companyShops(world, company.id)),
    goals: Map.unmodifiable(command.goals),
  );
  return null;
}

/// [company]'s shops of every scale: trading in full, asleep in districts
/// run by formula, and across countries.
int companyShops(WorldState world, CompanyId company) {
  var shops = 0;
  for (final store in world.stores) {
    if (store.company == company && store.isTrading) shops++;
  }
  for (final district in world.sleepers) {
    for (final shop in district.shops) {
      if (shop.company == company) shops++;
    }
  }
  for (final country in world.national?.countries ?? const <CountryState>[]) {
    for (final block in country.blocks) {
      if (block.company == company) shops += block.stores;
    }
  }
  return shops;
}

Refusal? _fireDirector(WorldState world, FireDirector command) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  if (company.director == null) return const Refusal('noDirector');
  company.director = null;
  return null;
}

/// The store, or the reason [actor] can't act on it.
(Store?, Refusal?) _ownedStore(WorldState world, PersonId actor, StoreId id) {
  if (!_inRange(id.index, world.stores.length)) {
    return (null, const Refusal('unknownStore'));
  }
  final store = world.stores[id.index];
  if (world.companies[store.company.index].owner != actor) {
    return (null, const Refusal('notYourStore'));
  }
  if (!store.isTrading) return (null, const Refusal('storeClosed'));
  return (store, null);
}

/// The company, or the reason [actor] can't act on it.
(Company?, Refusal?) _ownedCompany(
  WorldState world,
  PersonId actor,
  CompanyId id,
) {
  if (!_inRange(id.index, world.companies.length)) {
    return (null, const Refusal('unknownCompany'));
  }
  final company = world.companies[id.index];
  if (company.owner != actor) {
    return (null, const Refusal('notYourCompany'));
  }
  if (!company.isActive) return (null, const Refusal('companyLiquidated'));
  return (company, null);
}

Refusal? _injectCapital(
  WorldState world,
  Ledger ledger,
  InjectCapital command,
) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  if (command.amount <= Money.zero) return const Refusal('amountNotPositive');
  // A subsidiary's capital comes from its parent, the rest's from the
  // holding.
  final holder = holderOf(world, company);
  if (holder.accounts[AccountKind.cash] < command.amount) {
    return Refusal(
      company.parent == null ? 'notEnoughHoldingCash' : 'notEnoughParentCash',
    );
  }
  injectCapital(ledger, holder, company, command.amount);
  return null;
}

/// Who puts [capital] into [company] for a purchase, or into a new company
/// if null: whoever holds it (see [holderOf]); with the refusal if they lack
/// the cash.
(LedgerParty, Refusal?) _capitalFrom(
  WorldState world,
  Person person,
  Company? company,
  Money capital,
) {
  final holder = company == null ? person : holderOf(world, company);
  if (holder.accounts[AccountKind.cash] < capital) {
    return (
      holder,
      Refusal(
        company?.parent == null
            ? 'notEnoughHoldingCash'
            : 'notEnoughParentCash',
      ),
    );
  }
  return (holder, null);
}

/// Who holds [company] and so funds it and takes its dividends: its parent
/// company, or its owner's holding, that is its owner.
LedgerParty holderOf(WorldState world, Company company) =>
    switch (company.parent) {
      final parent? => world.companies[parent.index],
      null => world.persons[company.owner.index],
    };

Refusal? _foundCompany(WorldState world, Ledger ledger, FoundCompany command) {
  final problem = _nameProblem(command.name);
  if (problem != null) return problem;
  if (command.capital <= Money.zero) {
    return const Refusal('amountNotPositive');
  }
  final LedgerParty holder;
  if (command.parent case final parentId?) {
    final (parent, error) = _ownedCompany(world, command.actor, parentId);
    if (parent == null) return error;
    holder = parent;
  } else {
    holder = world.persons[command.actor.index];
  }
  if (holder.accounts[AccountKind.cash] < command.capital) {
    return Refusal(
      command.parent == null ? 'notEnoughHoldingCash' : 'notEnoughParentCash',
    );
  }
  final company = world.addCompany(command.name, command.actor)
    ..parent = command.parent;
  injectCapital(ledger, holder, company, command.capital);
  return null;
}

Refusal? _payDividend(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  PayDividend command,
) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  if (command.amount <= Money.zero) return const Refusal('amountNotPositive');
  if (company.accounts[AccountKind.cash] < command.amount) {
    return const Refusal('notEnoughCompanyCash');
  }
  if (company.accounts.retainedEarnings < command.amount) {
    return const Refusal('dividendsFromProfits');
  }
  final owner = world.persons[command.actor.index];
  // Outside investors in a software company take their share.
  final owners = payInvestors(
    world,
    ledger,
    company.id,
    command.amount,
    AccountKind.dividends,
    EntryReason.dividend,
  );
  final taxes = content.taxesOf(world.residence(content, owner.id));
  // A subsidiary pays up to its parent, which pays the dividend rate on it,
  // as the holding does (owner's choice, 2026-11-17). The parent may pay it
  // on; it is not the parent's profit, so the group's profit counts it once,
  // less that tax.
  if (company.parent case final id?) {
    final parent = world.companies[id.index];
    ledger.pay(
      payer: company,
      payerAccount: AccountKind.dividends,
      payee: parent,
      payeeAccount: AccountKind.dividendsReceived,
      amount: owners,
      reason: EntryReason.dividend,
    );
    final tax = taxes == null ? Money.zero : owners.times(taxes.dividendRate);
    if (tax > Money.zero) {
      ledger.pay(
        payer: parent,
        payerAccount: AccountKind.taxes,
        payee: world.government,
        payeeAccount: AccountKind.revenue,
        amount: tax,
        reason: EntryReason.dividendTax,
      );
    }
    return null;
  }
  ledger.pay(
    payer: company,
    payerAccount: AccountKind.dividends,
    payee: owner,
    payeeAccount: AccountKind.dividends,
    amount: owners,
    reason: EntryReason.dividend,
  );
  if (taxes != null) {
    final tax = owners.times(taxes.dividendRate);
    if (tax > Money.zero) {
      ledger.pay(
        payer: owner,
        payerAccount: AccountKind.taxes,
        payee: world.government,
        payeeAccount: AccountKind.revenue,
        amount: tax,
        reason: EntryReason.dividendTax,
      );
    }
  }
  return null;
}

Refusal? _takeLoan(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  TakeLoan command,
) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final refusal = _loanRefusal(
    world,
    content,
    command.amount,
    command.termMonths,
  );
  if (refusal != null) return refusal;
  final person = world.persons[command.actor.index];
  if (command.guarantee) {
    if (command.amount > guaranteeRoom(world, content, person)) {
      return const Refusal('cannotBackGuarantee');
    }
  } else {
    final credit = earningsCredit(world, content, company);
    if (command.amount > credit) {
      return credit == Money.zero
          ? const Refusal('bankWantsGuarantee')
          : Refusal('bankLendsAtMost', amount: credit);
    }
  }
  _lend(
    world,
    content,
    ledger,
    company,
    person,
    command.amount,
    command.termMonths,
    guarantor: command.guarantee ? person : null,
  );
  return null;
}

/// Why the bank won't lend [amount] over [termMonths] to anyone, or null.
Refusal? _loanRefusal(
  WorldState world,
  ContentDb content,
  Money amount,
  int termMonths,
) {
  final most = content.finance.maxTermMonths;
  if (amount <= Money.zero) return const Refusal('amountNotPositive');
  if (termMonths < 1 || termMonths > most) {
    return Refusal('termRange', count: most);
  }
  if (world.bank.accounts[AccountKind.cash] < amount) {
    return const Refusal('bankCannotLend');
  }
  return null;
}

/// The loan for a purchase of [amount] by [company], owned by [owner], as
/// [splitLoan] has the bank lend it; null when nothing is borrowed. The
/// owner spends [spent] of their cash on it, and the company buys a store
/// that earns [extra] a year.
({Money unsecured, Money guaranteed})? _purchaseLoan(
  WorldState world,
  ContentDb content,
  Company? company,
  Person owner,
  Money amount, {
  Money spent = Money.zero,
  Money extra = Money.zero,
}) => amount == Money.zero
    ? null
    : splitLoan(
        amount,
        credit: company == null
            ? Money.zero
            : earningsCredit(world, content, company, extra: extra),
        guarantee: guaranteeRoom(world, content, owner, spent: spent),
      );

/// The loan of [borrow] over [termMonths] towards a purchase by [company],
/// owned by [owner], as [_purchaseLoan] has the bank lend it, or why the
/// bank won't. Borrowing nothing is no loan and no refusal.
(({Money unsecured, Money guaranteed})?, Refusal?) _borrowing(
  WorldState world,
  ContentDb content,
  Company? company,
  Person owner,
  Money borrow,
  int termMonths, {
  Money spent = Money.zero,
  Money extra = Money.zero,
}) {
  if (borrow == Money.zero) return (null, null);
  if (_loanRefusal(world, content, borrow, termMonths) case final refusal?) {
    return (null, refusal);
  }
  final loan = _purchaseLoan(
    world,
    content,
    company,
    owner,
    borrow,
    spent: spent,
    extra: extra,
  );
  return loan == null ? (null, const Refusal('bankWillNotLend')) : (loan, null);
}

/// Lends [company] [amount] over [termMonths] for a takeover, as for any
/// purchase: on its earnings with the target's [earnings] added, then on
/// its owner's guarantee. False if the bank won't.
bool lendForTakeover(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  Company company,
  Money amount,
  int termMonths,
  Money earnings,
) {
  if (_loanRefusal(world, content, amount, termMonths) != null) return false;
  final owner = world.persons[company.owner.index];
  final loan = _purchaseLoan(
    world,
    content,
    company,
    owner,
    amount,
    extra: earnings,
  );
  if (loan == null) return false;
  _lendFor(world, content, ledger, company, owner, loan, termMonths);
  return true;
}

/// Whether the bank would lend [company] [amount] for a takeover, as
/// [lendForTakeover] does.
bool wouldLendForTakeover(
  WorldState world,
  ContentDb content,
  Company company,
  Money amount,
  int termMonths,
  Money earnings,
) =>
    _loanRefusal(world, content, amount, termMonths) == null &&
    _purchaseLoan(
          world,
          content,
          company,
          world.persons[company.owner.index],
          amount,
          extra: earnings,
        ) !=
        null;

/// Lends [amount] to [company] over [termMonths] at the bank's rate for its
/// [owner] today, guaranteed by [guarantor] if given.
void _lend(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  Company company,
  Person owner,
  Money amount,
  int termMonths, {
  Person? guarantor,
}) {
  final rate = lendingRate(
    content,
    world.macro.policyRate,
    world.today,
    guaranteed: guarantor != null,
    lastBankruptcy: owner.lastBankruptcy,
  );
  world.loans.add(
    Loan(
      number: world.nextLoanNumber++,
      company: company.id,
      principal: amount,
      outstanding: amount,
      rate: rate,
      installmentsLeft: termMonths,
      guarantor: guarantor?.id,
      accruedTo: world.today,
    ),
  );
  ledger.pay(
    payer: world.bank,
    payerAccount: AccountKind.loans,
    payee: company,
    payeeAccount: AccountKind.loans,
    amount: amount,
    reason: EntryReason.loan,
  );
}

/// Lends [loan] to [company]: what its earnings carry, then what [owner]
/// guarantees, each as a loan of its own.
void _lendFor(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  Company company,
  Person owner,
  ({Money unsecured, Money guaranteed}) loan,
  int termMonths,
) {
  if (loan.unsecured > Money.zero) {
    _lend(world, content, ledger, company, owner, loan.unsecured, termMonths);
  }
  if (loan.guaranteed > Money.zero) {
    _lend(
      world,
      content,
      ledger,
      company,
      owner,
      loan.guaranteed,
      termMonths,
      guarantor: owner,
    );
  }
}

Refusal? _repayLoan(WorldState world, Ledger ledger, RepayLoan command) {
  final loan = world.loans.where((l) => l.number == command.loan).firstOrNull;
  if (loan == null) return const Refusal('unknownLoan');
  final (company, error) = _ownedCompany(world, command.actor, loan.company);
  if (company == null) return error;
  if (command.amount <= Money.zero) return const Refusal('amountNotPositive');
  if (command.amount > loan.outstanding) {
    return const Refusal('moreThanLoan');
  }
  final interest = loan.interestTo(world.today);
  if (company.accounts[AccountKind.cash] < interest + command.amount) {
    return const Refusal('notEnoughCompanyCash');
  }
  if (interest > Money.zero) {
    ledger.pay(
      payer: company,
      payerAccount: AccountKind.interest,
      payee: world.bank,
      payeeAccount: AccountKind.revenue,
      amount: interest,
      reason: EntryReason.interest,
    );
  }
  ledger.pay(
    payer: company,
    payerAccount: AccountKind.loans,
    payee: world.bank,
    payeeAccount: AccountKind.loans,
    amount: command.amount,
    reason: EntryReason.loanRepayment,
  );
  loan
    ..accruedTo = world.today
    ..outstanding -= command.amount;
  if (loan.outstanding == Money.zero) world.loans.remove(loan);
  return null;
}

Refusal? _openStore(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  OpenStore command,
) {
  if (!_inRange(command.site.index, content.sites.length)) {
    return const Refusal('unknownSite');
  }
  final site = content.sites[command.site.index];
  if (world.storeAt(site.id) != null) return const Refusal('siteTaken');
  if (command.brand == null && command.name.isEmpty) {
    return const Refusal('storeNeedsName');
  }
  if (!_inRange(command.format.index, content.formats.length)) {
    return const Refusal('unknownFormat');
  }
  final format = content.formats[command.format.index];
  var (brand, brandError) = _actorsBrand(
    world,
    command.actor,
    command.brand,
    format.id,
  );
  if (brandError != null) return brandError;
  // A site with room may open a bigger shop, built out as it is fitted.
  final area = command.area ?? site.area;
  if (!site.openingAreas(format).contains(area)) {
    return Refusal('floorNotOffered', count: area);
  }
  if (command.capital.isNegative) return const Refusal('capitalNegative');
  final person = world.persons[command.actor.index];
  Company? company;
  if (command.company case final id?) {
    final (owned, error) = _ownedCompany(world, command.actor, id);
    if (owned == null) return error;
    company = owned;
  }
  final market = content.markets[site.market.index];
  if (_ceilingFor(
        world,
        content,
        company?.owner ?? command.actor,
        market.country,
        market.region,
        format.id,
      )
      case final refusal?) {
    return refusal;
  }
  // A subsidiary's capital comes from its parent, any other's from the
  // holding.
  final (holder, short) = _capitalFrom(world, person, company, command.capital);
  if (short != null) return short;
  final cash =
      (company?.accounts[AccountKind.cash] ?? Money.zero) +
      command.capital +
      command.borrow;
  final openingCost = shopOpeningCost(
    content,
    site,
    format,
    world.macroAt(content, site.market).priceIndex,
    area: area,
  );
  if (cash < openingCost) {
    return Refusal('cannotPayOpening', amount: openingCost);
  }
  final (loan, loanError) = _borrowing(
    world,
    content,
    company,
    person,
    command.borrow,
    command.termMonths,
    spent: identical(holder, person) ? command.capital : Money.zero,
  );
  if (loanError != null) return loanError;
  company ??= world.addCompany(brand?.name ?? command.name, person.id);
  // An AI owner's shops all trade under its brand.
  if (brand == null && command.actor != world.player) {
    brand = aiBrand(world, content, command.actor, format.id, company.name);
  }
  if (command.capital > Money.zero) {
    injectCapital(ledger, holder, company, command.capital);
  }
  if (loan != null) {
    _lendFor(world, content, ledger, company, person, loan, command.termMonths);
  }
  final store = world.addStore(
    content,
    name: command.name,
    company: company.id,
    site: site,
    prices: List.filled(content.products.length, null),
    staff: List.filled(DaySlot.values.length, 0),
    opensOn: world.today + site.buildDays,
    format: format.id,
    area: area,
  );
  if (brand != null) brandStore(world, content, store, brand);
  if (openingCost > Money.zero) {
    invest(
      ledger,
      company,
      payee: world.landlords,
      payeeAccount: AccountKind.revenue,
      amount: openingCost,
      store: store.id,
    );
    store.fittings = openingCost;
  }
  return null;
}

Refusal? _setStaffing(
  WorldState world,
  ContentDb content,
  SetStaffing command,
) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (command.staff.length != DaySlot.values.length) {
    return Refusal('staffEachSlot', count: DaySlot.values.length);
  }
  final most = content.operations.maxStaffPerSlot;
  if (command.staff.any((count) => count < 0 || count > most)) {
    return Refusal('staffRange', count: most);
  }
  store.staff.setAll(0, command.staff);
  return null;
}

Refusal? _buyResearch(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BuyResearch command,
) {
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  if (!_inRange(command.market.index, content.markets.length)) {
    return const Refusal('unknownMarket');
  }
  if (!_inRange(command.tier.index, content.researchTiers.length)) {
    return const Refusal('unknownResearch');
  }
  final tier = content.researchTiers[command.tier.index];
  final cost = tier.cost.times(
    world.macroAt(content, command.market).priceIndex,
  );
  if (company.accounts[AccountKind.cash] < cost) {
    return const Refusal('notEnoughCompanyCash');
  }
  if (cost > Money.zero) {
    ledger.pay(
      payer: company,
      payerAccount: AccountKind.research,
      payee: world.services,
      payeeAccount: AccountKind.revenue,
      amount: cost,
      reason: EntryReason.research,
    );
  }
  world.reports.add(
    commissionStudy(
      world,
      content,
      buyer: command.actor,
      market: command.market,
      tier: tier,
    ),
  );
  return null;
}

Refusal? _hireManager(
  WorldState world,
  ContentDb content,
  HireManager command,
) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (!_inRange(command.grade.index, content.managers.grades.length)) {
    return const Refusal('unknownManagerGrade');
  }
  if (!_inRange(command.strategy.index, content.strategies.length)) {
    return const Refusal('unknownStrategy');
  }
  if (command.duties.length != ManagerDuty.values.length) {
    return Refusal('eachDuty', count: ManagerDuty.values.length);
  }
  if (!command.duties.contains(true)) {
    return const Refusal('managerNeedsDuty');
  }
  final current = store.manager;
  store.manager = Manager(
    grade: command.grade,
    strategy: command.strategy,
    duties: List.unmodifiable(command.duties),
    hiredOn: current != null && current.grade == command.grade
        ? current.hiredOn
        : world.today,
  );
  return null;
}

Refusal? _fireManager(WorldState world, FireManager command) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (store.manager == null) return const Refusal('noManager');
  store.manager = null;
  return null;
}

Refusal? _closeStore(WorldState world, Ledger ledger, CloseStore command) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  closeStore(world, ledger, store);
  return null;
}

Refusal? _setPrice(WorldState world, ContentDb content, SetPrice command) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (!_inRange(command.product.index, content.products.length)) {
    return const Refusal('unknownProduct');
  }
  if (store.prices[command.product.index] == null) {
    return const Refusal('notListed');
  }
  if (command.price <= Money.zero) return const Refusal('priceNotPositive');
  store.prices[command.product.index] = command.price;
  return null;
}

Refusal? _placeOrder(WorldState world, ContentDb content, PlaceOrder command) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (!_inRange(command.supplier.index, content.suppliers.length)) {
    return const Refusal('unknownSupplier');
  }
  final supplier = content.suppliers[command.supplier.index];
  if (supplier.country != content.countryOf(store.market)) {
    return Refusal('supplierElsewhere', supplier: supplier.id);
  }
  if (command.lines.isEmpty) return const Refusal('orderEmpty');
  final seen = <int>{};
  for (final (:product, :quantity) in command.lines) {
    if (!_inRange(product.index, content.products.length)) {
      return const Refusal('unknownProduct');
    }
    if (!seen.add(product.index)) {
      return Refusal('productTwice', product: product);
    }
    if (!supplier.carries[product.index]) {
      return Refusal(
        'supplierDoesNotSell',
        supplier: supplier.id,
        product: product,
      );
    }
    // Made or bought, never both: what the owner's factory makes for this
    // shop it buys only from it.
    if (factoryFor(world, content, store, content.products[product.index]) !=
        null) {
      return Refusal('madeInHouse', product: product);
    }
    if (store.prices[product.index] == null) {
      return Refusal('storeDoesNotList', product: product);
    }
    if (quantity < supplier.minOrderUnits) {
      return Refusal(
        'belowMinimum',
        product: product,
        supplier: supplier.id,
        count: supplier.minOrderUnits,
      );
    }
    if (quantity > store.storageUnits) {
      return Refusal('overCapacity', product: product);
    }
  }
  // Less the buying terms the store's company has earned by its size.
  final terms =
      Fx.one - buyingDiscount(content, world.companies[store.company.index]);
  world.orders.add(
    PurchaseOrder(
      number: world.nextOrderNumber++,
      store: store.id,
      supplier: supplier.id,
      arrival: world.today + supplier.leadTimeDays,
      lines: [
        for (final (:product, :quantity) in command.lines)
          OrderLine(
            product: product,
            quantity: quantity,
            unitPrice: supplier
                .unitPrice(
                  content.products[product.index],
                  quantity,
                  world.macroOf(supplier.country).priceIndex,
                )
                .times(terms),
          ),
      ],
    ),
  );
  return null;
}

Refusal? _listProduct(
  WorldState world,
  ContentDb content,
  ListProduct command,
) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (!_inRange(command.product.index, content.products.length)) {
    return const Refusal('unknownProduct');
  }
  if (store.prices[command.product.index] != null) {
    return const Refusal('alreadyListed');
  }
  final format = content.formats[store.format.index];
  final product = content.products[command.product.index];
  if (!format.sells[product.category.index]) {
    return Refusal('formatDoesNotSell', format: format.id, product: product.id);
  }
  if (store.listedProducts >= store.shelfSlots) {
    return const Refusal('shelvesFull');
  }
  if (command.price <= Money.zero) return const Refusal('priceNotPositive');
  store.prices[command.product.index] = command.price;
  return null;
}

Refusal? _clearStock(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  ClearStock command,
) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (!_inRange(command.product.index, content.products.length)) {
    return const Refusal('unknownProduct');
  }
  final product = content.products[command.product.index];
  final fashion = content.categories[product.category.index].fashion;
  if (fashion == null) return const Refusal('notFashion');
  if (command.days < 0) return const Refusal('clearanceAge');
  final cleared = store.stock[product.id.index].clearAged(
    world.today,
    command.days,
  );
  if (cleared.units == 0) return null;
  final company = world.companies[store.company.index];
  ledger.post(
    company,
    debit: AccountKind.writeOffs,
    credit: AccountKind.inventory,
    amount: cleared.cost,
    reason: EntryReason.clearance,
    store: store.id,
    product: product.id,
    units: cleared.units,
  );
  // The jobber, from beyond the districts played, takes back part of what
  // was lost.
  final paid = cleared.cost.times(fashion.clearance);
  if (paid > Money.zero) {
    ledger.pay(
      payer: world.elsewhere,
      payerAccount: AccountKind.spending,
      payee: company,
      payeeAccount: AccountKind.writeOffs,
      amount: paid,
      reason: EntryReason.clearance,
      store: store.id,
      product: product.id,
    );
  }
  return null;
}

Refusal? _delistProduct(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  DelistProduct command,
) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (!_inRange(command.product.index, content.products.length)) {
    return const Refusal('unknownProduct');
  }
  if (store.prices[command.product.index] == null) {
    return const Refusal('notListed');
  }
  store.prices[command.product.index] = null;
  final cleared = store.stock[command.product.index].clear();
  if (cleared.units > 0) {
    ledger.post(
      world.companies[store.company.index],
      debit: AccountKind.writeOffs,
      credit: AccountKind.inventory,
      amount: cleared.cost,
      reason: EntryReason.delisting,
      store: store.id,
      product: command.product,
      units: cleared.units,
    );
  }
  return null;
}

bool _inRange(int index, int length) => index >= 0 && index < length;

/// The largest share of its sales a store may spend on marketing.
const Fx maxMarketingShare = Fx.raw(2500);

Refusal? _setMarketing(WorldState world, SetMarketing command) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (command.share.isNegative) return const Refusal('shareNegative');
  if (command.share > maxMarketingShare) {
    return const Refusal('marketingCap');
  }
  store.marketingShare = command.share;
  return null;
}

const _nothingForSale = Refusal('nothingForSale');

Refusal? _buyStore(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BuyStore command,
) {
  if (content.acquisitions == null) return _nothingForSale;
  if (!_inRange(command.store.index, world.stores.length)) {
    return const Refusal('unknownStore');
  }
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final store = world.stores[command.store.index];
  if (!store.isTrading) return const Refusal('storeClosed');
  final owner = world.companies[store.company.index].owner;
  if (owner == command.actor) return const Refusal('alreadyOwnStore');
  if (owner == world.player) return const Refusal('ownerNotSelling');
  if (store.acquiredOn == world.today) {
    return const Refusal('justChangedHands');
  }
  final market = content.markets[store.market.index];
  if (_ceilingFor(
        world,
        content,
        company.owner,
        market.country,
        market.region,
        store.format,
      )
      case final refusal?) {
    return refusal;
  }
  final (brand, brandError) = _actorsBrand(
    world,
    command.actor,
    command.brand,
    store.format,
  );
  if (brandError != null) return brandError;
  final value = valueStore(world, content, store)!;
  final price = value.price;
  if (company.accounts[AccountKind.cash] + command.borrow < price) {
    return Refusal('cannotPayPrice', amount: price);
  }
  final buyer = world.persons[command.actor.index];
  final (loan, loanError) = _borrowing(
    world,
    content,
    company,
    buyer,
    command.borrow,
    command.termMonths,
    extra: value.earnings,
  );
  if (loanError != null) return loanError;
  if (loan != null) {
    _lendFor(world, content, ledger, company, buyer, loan, command.termMonths);
  }
  transferStore(world, ledger, store, company, price);
  if (brand != null) {
    brandStore(world, content, store, brand);
  } else {
    takeOverName(world, content, store, command.actor);
  }
  return null;
}

Refusal? _sellStore(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  SellStore command,
) {
  if (content.acquisitions == null) return _nothingForSale;
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  if (sellToBestBuyer(world, content, ledger, store) == null) {
    return const Refusal('noBuyer');
  }
  return null;
}

Refusal? _buyCompany(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BuyCompany command,
) {
  if (content.acquisitions == null) return _nothingForSale;
  if (!_inRange(command.company.index, world.companies.length)) {
    return const Refusal('unknownCompany');
  }
  final company = world.companies[command.company.index];
  if (!company.isActive) return const Refusal('companyLiquidated');
  if (company.owner == command.actor) {
    return const Refusal('alreadyOwnCompany');
  }
  if (company.owner == world.player) return const Refusal('ownerNotSelling');
  final price = companyPrice(world, content, company)!;
  final buyer = world.persons[command.actor.index];
  if (buyer.accounts[AccountKind.cash] + command.borrow < price) {
    return Refusal('holdingCashShort', amount: price);
  }
  if (command.borrow != Money.zero) {
    final refusal = _loanRefusal(
      world,
      content,
      command.borrow,
      command.termMonths,
    );
    if (refusal != null) return refusal;
    if (command.borrow > price) {
      return const Refusal('borrowOverPrice');
    }
    final credit = earningsCredit(world, content, company);
    if (command.borrow > credit) {
      return credit == Money.zero
          ? const Refusal('noLoanOnEarnings')
          : Refusal('bankLendsItAtMost', amount: credit);
    }
    _lend(
      world,
      content,
      ledger,
      company,
      buyer,
      command.borrow,
      command.termMonths,
    );
  }
  transferCompany(
    world,
    content,
    ledger,
    company,
    buyer,
    price,
    financed: command.borrow,
  );
  // Its shops can't stay under the seller's brands.
  for (final store in world.stores) {
    final brand = store.brand;
    if (store.company == company.id &&
        brand != null &&
        world.brands[brand.index].owner != buyer.id) {
      takeOverName(world, content, store, buyer.id);
    }
  }
  return null;
}

/// The actor's factory [id], if it is theirs and not closed.
(Factory?, Refusal?) _ownedFactory(
  WorldState world,
  PersonId actor,
  FactoryId id,
) {
  if (!_inRange(id.index, world.factories.length)) {
    return (null, const Refusal('unknownFactory'));
  }
  final factory = world.factories[id.index];
  final company = world.companies[factory.company.index];
  if (company.owner != actor) return (null, const Refusal('notYourFactory'));
  if (factory.status == FactoryStatus.closed || !company.isActive) {
    return (null, const Refusal('factoryClosed'));
  }
  return (factory, null);
}

Refusal? _buildFactory(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BuildFactory command,
) {
  final factories = content.factories;
  if (factories == null) return const Refusal('noFactories');
  if (!_inRange(command.kind.index, factories.kinds.length)) {
    return const Refusal('unknownFactoryKind');
  }
  if (!_inRange(command.country.index, content.countries.length)) {
    return const Refusal('unknownCountry');
  }
  final problem = _nameProblem(command.name);
  if (problem != null) return problem;
  if (command.shifts < 0 || command.shifts > factories.maxShifts) {
    return Refusal('shiftsRange', count: factories.maxShifts);
  }
  if (!_inRange(command.size, factories.sizes.length)) {
    return Refusal('factorySizeRange', count: factories.sizes.length);
  }
  if (command.capital.isNegative) return const Refusal('capitalNegative');
  final kind = factories.sized(command.kind, command.size);
  final serves = [
    for (var c = 0; c < content.countries.length; c++)
      c == command.country.index,
  ];
  if (command.serves case final wanted?) {
    final refusal = _servesRefusal(content, kind, command.country, wanted);
    if (refusal != null) return refusal;
    serves.setAll(0, wanted);
  }
  final person = world.persons[command.actor.index];
  Company? company;
  if (command.company case final id?) {
    final (owned, error) = _ownedCompany(world, command.actor, id);
    if (owned == null) return error;
    company = owned;
  }
  // A subsidiary's capital comes from its parent, any other's from the
  // holding.
  final (holder, short) = _capitalFrom(world, person, company, command.capital);
  if (short != null) return short;
  final cost = kind.buildCost.times(world.macroOf(command.country).priceIndex);
  final cash =
      (company?.accounts[AccountKind.cash] ?? Money.zero) +
      command.capital +
      command.borrow;
  if (cash < cost) return Refusal('cannotPayFactory', amount: cost);
  final (loan, loanError) = _borrowing(
    world,
    content,
    company,
    person,
    command.borrow,
    command.termMonths,
    spent: identical(holder, person) ? command.capital : Money.zero,
  );
  if (loanError != null) return loanError;
  company ??= world.addCompany(command.name, person.id);
  if (command.capital > Money.zero) {
    injectCapital(ledger, holder, company, command.capital);
  }
  if (loan != null) {
    _lendFor(world, content, ledger, company, person, loan, command.termMonths);
  }
  final id = FactoryId(world.factories.length);
  world.factories.add(
    Factory(
      id: id,
      kind: kind.id,
      company: company.id,
      country: command.country,
      name: command.name,
      opensOn: world.today + kind.buildDays,
      builtFor: cost,
      shifts: command.shifts,
      serves: serves,
    )..size = command.size,
  );
  if (cost > Money.zero) {
    invest(
      ledger,
      company,
      payee: world.landlords,
      payeeAccount: AccountKind.revenue,
      amount: cost,
      factory: id,
    );
    world.factories[id.index].book = cost;
  }
  return null;
}

Refusal? _setFactoryShifts(
  WorldState world,
  ContentDb content,
  SetFactoryShifts command,
) {
  final (factory, error) = _ownedFactory(world, command.actor, command.factory);
  if (factory == null) return error;
  final most = content.factories!.maxShifts;
  if (command.shifts < 0 || command.shifts > most) {
    return Refusal('shiftsRange', count: most);
  }
  factory.shifts = command.shifts;
  return null;
}

/// The most a factory may take off its rivals' wholesale prices.
final maxRivalDiscount = Fx.parse('0.50');

Refusal? _setFactoryTerms(
  WorldState world,
  ContentDb content,
  SetFactoryTerms command,
) {
  final (factory, error) = _ownedFactory(world, command.actor, command.factory);
  if (factory == null) return error;
  final refusal = _servesRefusal(
    content,
    content.factories!.kinds[factory.kind.index],
    factory.country,
    command.serves,
  );
  if (refusal != null) return refusal;
  if (command.rivalDiscount case final discount?
      when discount.isNegative || discount > maxRivalDiscount) {
    return const Refusal('rivalDiscountRange');
  }
  factory.serves.setAll(0, command.serves);
  factory.rivalDiscount = command.rivalDiscount;
  return null;
}

/// Why a factory of [kind] in [country] can't deliver to the countries
/// [serves] lists, or null if it can: one flag per country, its own set,
/// and no other if its goods don't travel.
Refusal? _servesRefusal(
  ContentDb content,
  FactoryKindDef kind,
  CountryId country,
  List<bool> serves,
) {
  if (serves.length != content.countries.length) {
    return Refusal('servesEachCountry', count: content.countries.length);
  }
  if (!serves[country.index]) return const Refusal('servesItsCountry');
  if (!kind.exports) {
    for (var c = 0; c < serves.length; c++) {
      if (serves[c] && c != country.index) return const Refusal('factoryLocal');
    }
  }
  return null;
}

Refusal? _closeFactory(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  CloseFactory command,
) {
  final (factory, error) = _ownedFactory(world, command.actor, command.factory);
  if (factory == null) return error;
  // Its contracts are broken, each at its fee.
  if (content.factories?.sales case final sales?) {
    for (final contract in [...world.contracts]) {
      if (contract.factory == factory.id &&
          !contract.ended &&
          world.today < contract.ends) {
        breakContract(world, content, ledger, sales, contract);
      }
    }
  }
  final company = world.companies[factory.company.index];
  writeOffFixed(ledger, company, factory.book, factory: factory.id);
  factory
    ..status = FactoryStatus.closed
    ..book = Money.zero;
  return null;
}

Refusal? _orderFromFactory(
  WorldState world,
  ContentDb content,
  OrderFromFactory command,
) {
  final (store, error) = _ownedStore(world, command.actor, command.store);
  if (store == null) return error;
  final factories = content.factories;
  if (factories == null ||
      !_inRange(command.factory.index, world.factories.length)) {
    return const Refusal('unknownFactory');
  }
  final factory = world.factories[command.factory.index];
  final maker = world.companies[factory.company.index];
  if (!factory.runsOn(world.today) || !maker.isActive) {
    return const Refusal('factoryNotMaking');
  }
  final country = content.countryOf(store.market);
  if (!factory.servesCountry(country)) {
    return const Refusal('factoryDoesNotServe');
  }
  final own = maker.owner == command.actor;
  final discount = factory.rivalDiscount;
  if (!own && discount == null) return const Refusal('factoryExclusive');
  if (command.lines.isEmpty) return const Refusal('orderEmpty');
  final kind = factories.sized(factory.kind, factory.size);
  final level = world.macroOf(country).priceIndex;
  final seen = <int>{};
  final quotes = <({SupplierDef supplier, Money price})>[];
  var total = 0;
  for (final (:product, :quantity) in command.lines) {
    if (!_inRange(product.index, content.products.length)) {
      return const Refusal('unknownProduct');
    }
    if (!seen.add(product.index)) {
      return Refusal('productTwice', product: product);
    }
    final def = content.products[product.index];
    if (!kindMakes(kind, def)) {
      return Refusal('factoryDoesNotMake', product: product);
    }
    if (store.prices[product.index] == null) {
      return Refusal('storeDoesNotList', product: product);
    }
    if (quantity < kind.minOrderUnits) {
      return Refusal(
        'factoryMinimum',
        product: product,
        count: kind.minOrderUnits,
      );
    }
    if (quantity > store.storageUnits) {
      return Refusal('overCapacity', product: product);
    }
    final quote = marketQuote(content, country, def, quantity, level);
    if (quote == null) return Refusal('factoryDoesNotMake', product: product);
    quotes.add(quote);
    total += quantity;
  }
  if (!own && total > factory.spareFor(kind, world.today)) {
    return const Refusal('factoryFull');
  }
  final abroad = country != factory.country;
  final making = world.macroOf(factory.country).priceIndex;
  // What the store's wholesalers would charge it, its buying terms taken.
  final terms =
      Fx.one - buyingDiscount(content, world.companies[store.company.index]);
  var left = factory.capacityLeft(kind, world.today);
  final lines = <OrderLine>[];
  for (final (i, (:product, :quantity)) in command.lines.indexed) {
    final def = content.products[product.index];
    final quote = quotes[i];
    final price = factoryPrice(
      quote.price.times(terms),
      rivalDiscount: own ? null : discount,
    );
    final made = own ? (quantity < left ? quantity : left) : quantity;
    left -= made;
    if (made > 0) {
      var unitMargin =
          price -
          materialsCost(
            kind,
            def,
            making,
            saved: factorySaving(world, factory, product),
          );
      if (abroad) unitMargin -= price.times(kind.freight);
      factory.recordMade(
        world.today,
        made,
        own: own,
        margin: unitMargin.timesInt(made),
      );
    }
    lines.add(
      OrderLine(
        product: product,
        quantity: quantity,
        unitPrice: price,
        made: made,
        from: quote.supplier.id,
      ),
    );
  }
  world.orders.add(
    PurchaseOrder(
      number: world.nextOrderNumber++,
      store: store.id,
      supplier: quotes.first.supplier.id,
      arrival:
          world.today +
          factoryLeadTime(factories, kind, factory.country, country),
      lines: lines,
      factory: factory.id,
    ),
  );
  return null;
}

Refusal? _setLab(WorldState world, ContentDb content, SetLab command) {
  final (factory, error) = _ownedFactory(world, command.actor, command.factory);
  if (factory == null) return error;
  final labs = content.factories?.labs;
  if (labs == null) return const Refusal('noLabs');
  final limit = labBudgetLimit(world, labs, factory);
  if (command.budget.isNegative || command.budget > limit) {
    return Refusal('labBudgetRange', amount: limit);
  }
  if (command.project case final product?) {
    if (!_inRange(product.index, content.products.length)) {
      return const Refusal('unknownProduct');
    }
    final kind = content.factories!.kinds[factory.kind.index];
    if (!kindMakes(kind, content.products[product.index])) {
      return Refusal('factoryDoesNotMake', product: product);
    }
  }
  factory
    ..labBudget = command.budget
    ..project = command.project;
  // Its record starts when its lab takes it up.
  if (command.project case final product?) factory.lineFor(product);
  return null;
}

Refusal? _hireKeyPerson(
  WorldState world,
  ContentDb content,
  HireKeyPerson command,
) {
  final labs = content.factories?.labs;
  if (labs == null) return const Refusal('noLabs');
  if (!_inRange(command.person.index, world.keyPeople.length)) {
    return const Refusal('unknownKeyPerson');
  }
  final (factory, error) = _ownedFactory(world, command.actor, command.factory);
  if (factory == null) return error;
  final person = world.keyPeople[command.person.index];
  if (person.status != KeyStatus.candidate || person.forSoftware) {
    return const Refusal('keyPersonTaken');
  }
  if (labPeople(world, factory.id).length >= labs.maxPeople) {
    return Refusal('labFull', count: labs.maxPeople);
  }
  person
    ..status = KeyStatus.employed
    ..factory = factory.id
    ..since = world.today
    ..monthsWorked = 0;
  return null;
}

Refusal? _dismissKeyPerson(WorldState world, DismissKeyPerson command) {
  if (!_inRange(command.person.index, world.keyPeople.length)) {
    return const Refusal('unknownKeyPerson');
  }
  final person = world.keyPeople[command.person.index];
  final factory = person.factory;
  final software = person.software;
  final company = switch ((factory, software)) {
    (final factory?, _) => world.factories[factory.index].company,
    (_, final software?) => world.software[software.index].company,
    _ => null,
  };
  if (person.status != KeyStatus.employed ||
      company == null ||
      world.companies[company.index].owner != command.actor) {
    return const Refusal('notYourKeyPerson');
  }
  person
    ..status = KeyStatus.gone
    ..factory = null
    ..software = null;
  return null;
}

/// The fastest a director may be asked to grow a chain across a country:
/// new shops a month as a share of its shops.
const maxNationalRate = Fx.raw(1000);

/// The most shops run by formula one command opens.
const maxNationalOpenings = 20;

/// The competition authority's ceiling, in whole percent.
int ceilingPercent(CountryEconomy economy) =>
    economy.table.regional.ceiling.timesInt(100).roundToInt();

/// The competition authority's refusal of one more shop of [format] for
/// [owner] in the region keyed [region] of [country], if their shops of its
/// trade there already reach its ceiling; none without countries by formula
/// yet, or for a kind of shop they don't run.
Refusal? _ceilingFor(
  WorldState world,
  ContentDb content,
  PersonId owner,
  CountryId country,
  String? region,
  FormatId format,
) {
  final economy = world.national;
  final index = tableCountry(content, country);
  if (economy == null || index == null) return null;
  final key = formatTrades[content.formats[format.index].key];
  final trade = economy.table.trades.indexWhere((t) => t.key == key);
  if (trade < 0) return null;
  final state = economy.countries[index];
  final r = regionNamed(state.def, region);
  final held = ownerShops(
    world,
    content,
    economy,
    index,
    owner,
    trade,
    region: r,
  );
  return economy.roomIn(state, trade, r, held) < 1
      ? Refusal('regionCeiling', count: ceilingPercent(economy))
      : null;
}

Refusal? _openNational(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  OpenNational command,
) {
  final economy = currentNational(world, content);
  if (economy == null) return const Refusal('noNational');
  if (!_inRange(command.country.index, content.countries.length)) {
    return const Refusal('unknownCountry');
  }
  final index = tableCountry(content, command.country);
  if (index == null) return const Refusal('noNational');
  final country = economy.countries[index];
  if (!_inRange(command.region, country.regionCount) ||
      country.def.regions.isEmpty) {
    return const Refusal('unknownRegion');
  }
  if (!_inRange(command.format.index, content.formats.length)) {
    return const Refusal('unknownFormat');
  }
  final format = content.formats[command.format.index];
  final national = format.national;
  final tradeKey = formatTrades[format.key];
  final trade = economy.table.trades.indexWhere((t) => t.key == tradeKey);
  if (national == null || trade < 0) {
    return Refusal('formatNotNational', format: format.id);
  }
  if (!_inRange(command.strategy.index, content.strategies.length)) {
    return const Refusal('unknownStrategy');
  }
  if (command.count < 1 || command.count > maxNationalOpenings) {
    return Refusal('nationalCountRange', count: maxNationalOpenings);
  }
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final held = ownerShops(
    world,
    content,
    economy,
    index,
    company.owner,
    trade,
    region: command.region,
  );
  if (command.count > economy.roomIn(country, trade, command.region, held)) {
    return Refusal('regionCeiling', count: ceilingPercent(economy));
  }
  final cost = nationalFitOut(
    national,
    country,
    trade,
    command.region,
  ).timesInt(command.count);
  if (company.accounts[AccountKind.cash] + command.borrow < cost) {
    return Refusal('cannotPayNational', amount: cost);
  }
  final person = world.persons[command.actor.index];
  final (loan, loanError) = _borrowing(
    world,
    content,
    company,
    person,
    command.borrow,
    command.termMonths,
  );
  if (loanError != null) return loanError;
  if (loan != null) {
    _lendFor(world, content, ledger, company, person, loan, command.termMonths);
  }
  invest(
    ledger,
    company,
    payee: world.elsewhere,
    payeeAccount: AccountKind.revenue,
    amount: cost,
  );
  final strategy = content.strategies[command.strategy.index];
  final block = economy.open(
    index,
    company: company.id.index,
    trade: trade,
    format: format.id.index,
    strategy: strategy.id.index,
    region: command.region,
    count: command.count,
    perStore: national.salesIn(command.country),
    price: Fx.one + strategy.marketPosition,
    costs: nationalCosts(format, strategy, command.country),
  );
  if (cost > Money.zero) block.fittings += cost;
  return null;
}

Refusal? _buyNationalChain(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BuyNationalChain command,
) {
  if (content.acquisitions == null) return _nothingForSale;
  final economy = currentNational(world, content);
  if (economy == null) return const Refusal('noNational');
  if (!_inRange(command.country.index, content.countries.length)) {
    return const Refusal('unknownCountry');
  }
  final index = tableCountry(content, command.country);
  if (index == null) return const Refusal('noNational');
  final country = economy.countries[index];
  if (!_inRange(command.chain, country.chains.length)) {
    return const Refusal('unknownChain');
  }
  final chain = country.chains[command.chain];
  final value = valueChain(content, economy, country, chain);
  if (value == null) return const Refusal('chainNotForSale');
  if (!_inRange(command.format.index, content.formats.length)) {
    return const Refusal('unknownFormat');
  }
  final format = content.formats[command.format.index];
  final tradeKey = formatTrades[format.key];
  if (format.national == null ||
      economy.table.trades[chain.def.trade].key != tradeKey) {
    return Refusal('formatNotNational', format: format.id);
  }
  if (!_inRange(command.strategy.index, content.strategies.length)) {
    return const Refusal('unknownStrategy');
  }
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final held = ownerShops(
    world,
    content,
    economy,
    index,
    company.owner,
    chain.def.trade,
  );
  if (!economy.mayBuy(country, chain.def.trade, held, chain.stores)) {
    return Refusal('nationalCeiling', count: ceilingPercent(economy));
  }
  final price = value.price;
  if (company.accounts[AccountKind.cash] + command.borrow < price) {
    return Refusal('cannotPayPrice', amount: price);
  }
  final person = world.persons[command.actor.index];
  final (loan, loanError) = _borrowing(
    world,
    content,
    company,
    person,
    command.borrow,
    command.termMonths,
    extra: value.earnings,
  );
  if (loanError != null) return loanError;
  if (loan != null) {
    _lendFor(world, content, ledger, company, person, loan, command.termMonths);
  }
  // Its owners, beyond the districts played in full, take the price.
  ledger.pay(
    payer: company,
    payerAccount: AccountKind.businessAssets,
    payee: world.elsewhere,
    payeeAccount: AccountKind.revenue,
    amount: price,
    reason: EntryReason.storeSale,
  );
  final block = economy.buyChain(
    index,
    chain,
    company: company.id.index,
    format: format.id.index,
    strategy: command.strategy.index,
    cost: price,
  );
  carryFixed(ledger, company, block.fittings);
  return null;
}

Refusal? _sellNational(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  SellNational command,
) {
  if (content.acquisitions == null) return _nothingForSale;
  final economy = currentNational(world, content);
  if (economy == null) return const Refusal('noNational');
  if (!_inRange(command.country.index, content.countries.length)) {
    return const Refusal('unknownCountry');
  }
  final index = tableCountry(content, command.country);
  if (index == null) return const Refusal('noNational');
  final country = economy.countries[index];
  if (!_inRange(command.block, country.blocks.length)) {
    return const Refusal('unknownBlock');
  }
  final block = country.blocks[command.block];
  if (block.company != command.company.index) {
    return const Refusal('notYourCompany');
  }
  final (company, error) = _ownedCompany(world, command.actor, command.company);
  if (company == null) return error;
  final value = valueBlock(content, economy, country, block);
  if (value == null) return const Refusal('nothingForSale');
  final buyer = nationalBuyer(economy, country, block, value.price);
  if (buyer == null) return const Refusal('noChainBuyer');
  _sellBlock(world, ledger, economy, index, block, company, buyer, value.price);
  return null;
}

/// Books [company] selling [block] to [buyer] for [price]: the price from
/// the chain's owners beyond the districts played in full, against what the
/// company had paid for a chain it bought, and the shops to the chain.
void _sellBlock(
  WorldState world,
  Ledger ledger,
  CountryEconomy economy,
  int index,
  CompanyBlock block,
  Company company,
  Chain buyer,
  Money price,
) {
  ledger.pay(
    payer: world.elsewhere,
    payerAccount: AccountKind.spending,
    payee: company,
    payeeAccount: AccountKind.disposals,
    amount: price,
    reason: EntryReason.storeSale,
  );
  if (block.cost > Money.zero) {
    ledger.post(
      company,
      debit: AccountKind.disposals,
      credit: AccountKind.businessAssets,
      amount: block.cost,
      reason: EntryReason.storeSale,
    );
  }
  sellFixed(ledger, company, block.fittings);
  economy.sellBlock(index, block, buyer, price);
  block.fittings = Money.zero;
}

Refusal? _acceptOffer(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  AcceptNationalOffer command,
) {
  final economy = currentNational(world, content);
  if (economy == null) return const Refusal('noNational');
  final offer = economy.offers
      .where((offer) => offer.number == command.offer)
      .firstOrNull;
  if (offer == null || offer.expires.number < world.today.number) {
    return const Refusal('unknownOffer');
  }
  final (company, error) = _ownedCompany(
    world,
    command.actor,
    CompanyId(offer.block.company),
  );
  if (company == null) return error;
  if (offer.chain.cash < offer.price ||
      !offer.chain.isTrading ||
      !economy.mayBuy(
        economy.countries[offer.country],
        offer.block.trade,
        offer.chain.stores,
        offer.block.stores,
      )) {
    return const Refusal('offerWithdrawn');
  }
  _sellBlock(
    world,
    ledger,
    economy,
    offer.country,
    offer.block,
    company,
    offer.chain,
    offer.price,
  );
  return null;
}

Refusal? _declineOffer(
  WorldState world,
  ContentDb content,
  DeclineNationalOffer command,
) {
  final economy = currentNational(world, content);
  if (economy == null) return const Refusal('noNational');
  final offer = economy.offers
      .where((offer) => offer.number == command.offer)
      .firstOrNull;
  if (offer == null) return const Refusal('unknownOffer');
  final (company, error) = _ownedCompany(
    world,
    command.actor,
    CompanyId(offer.block.company),
  );
  if (company == null) return error;
  economy.offers.remove(offer);
  return null;
}

/// The most a software company may spend on marketing a month.
const maxSoftwareMarketing = Money(100000000000);

/// The furthest a software price may stray from the market's: this many
/// times it at most.
const maxSoftwarePriceTimes = 4;

(Software?, Refusal?) _ownedSoftware(
  WorldState world,
  PersonId actor,
  SoftwareId id,
) {
  if (!_inRange(id.index, world.software.length)) {
    return (null, const Refusal('unknownSoftware'));
  }
  final software = world.software[id.index];
  final company = world.companies[software.company.index];
  if (company.owner != actor) return (null, const Refusal('notYourSoftware'));
  if (!software.running || !company.isActive) {
    return (null, const Refusal('softwareClosed'));
  }
  return (software, null);
}

Refusal? _startSoftware(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  StartSoftware command,
) {
  final def = content.software;
  final market = world.softwareMarket;
  if (def == null || market == null) return const Refusal('noSoftware');
  if (!_inRange(command.country.index, content.countries.length)) {
    return const Refusal('unknownCountry');
  }
  if (!_inRange(command.field, market.fields.length)) {
    return const Refusal('unknownField');
  }
  final problem = _nameProblem(command.name);
  if (problem != null) return problem;
  if (command.capital.isNegative) return const Refusal('capitalNegative');
  final person = world.persons[command.actor.index];
  final Company company;
  if (command.company case final id?) {
    // Beside the company's other businesses, one software to a company.
    final (owned, error) = _ownedCompany(world, command.actor, id);
    if (owned == null) return error;
    if (holdsSoftware(world, owned.id)) return const Refusal('hasSoftware');
    final holder = holderOf(world, owned);
    if (holder.accounts[AccountKind.cash] < command.capital) {
      return Refusal(
        owned.parent == null ? 'notEnoughHoldingCash' : 'notEnoughParentCash',
      );
    }
    company = owned;
    if (command.capital > Money.zero) {
      injectCapital(ledger, holder, company, command.capital);
    }
  } else {
    if (person.accounts[AccountKind.cash] < command.capital) {
      return const Refusal('notEnoughHoldingCash');
    }
    company = world.addCompany(command.name, person.id);
    if (command.capital > Money.zero) {
      injectCapital(ledger, person, company, command.capital);
    }
  }
  world.software.add(
    Software(
      id: SoftwareId(world.software.length),
      company: company.id,
      country: command.country,
      name: command.name,
      founded: world.today,
      level: market.fields[command.field].standard - def.startGap,
      price: softwareReferencePrice(world, def, command.field),
      field: command.field,
    ),
  );
  return null;
}

Refusal? _setSoftwarePrice(
  WorldState world,
  ContentDb content,
  SetSoftwarePrice command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  if (sellsToBusinesses(content.software!, software)) {
    return const Refusal('businessByTender');
  }
  final most = softwareReferencePrice(
    world,
    content.software!,
    software.field,
  ).timesInt(maxSoftwarePriceTimes);
  if (command.price <= Money.zero || command.price > most) {
    return Refusal('softwarePriceRange', amount: most);
  }
  software.price = command.price;
  return null;
}

Refusal? _setSoftwareMarketing(
  WorldState world,
  ContentDb content,
  SetSoftwareMarketing command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  if (sellsToBusinesses(content.software!, software)) {
    return const Refusal('businessByTender');
  }
  if (command.budget.isNegative || command.budget > maxSoftwareMarketing) {
    return const Refusal(
      'softwareMarketingRange',
      amount: maxSoftwareMarketing,
    );
  }
  software.marketing = command.budget;
  return null;
}

Refusal? _hireSoftwarePerson(
  WorldState world,
  ContentDb content,
  HireSoftwarePerson command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  if (!_inRange(command.person.index, world.keyPeople.length)) {
    return const Refusal('unknownKeyPerson');
  }
  final person = world.keyPeople[command.person.index];
  if (person.status != KeyStatus.candidate || !person.forSoftware) {
    return const Refusal('keyPersonTaken');
  }
  final def = content.software!;
  if (softwarePeople(world, software.id).length >= def.maxPeople) {
    return Refusal('teamFull', count: def.maxPeople);
  }
  person
    ..status = KeyStatus.employed
    ..software = software.id
    ..since = world.today
    ..monthsWorked = 0;
  return null;
}

/// Whether [company] of the player's is listed.
bool _listed(WorldState world, CompanyId company) =>
    ownListing(world.stocks, company) != null;

Refusal? _raiseRound(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  RaiseRound command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  if (_listed(world, software.company)) return const Refusal('companyListed');
  final def = content.software!;
  final round = nextRound(def, software);
  if (round == null) {
    return software.stage == SoftwareStage.company
        ? const Refusal('noRoundsAsCompany')
        : const Refusal('noRoundsLeft');
  }
  if (command.share <= Fx.zero || command.share > round.share) {
    return Refusal(
      'roundShareRange',
      count: round.share.timesInt(100).roundToInt(),
    );
  }
  if (software.rounds.lastOrNull case final last?
      when monthOf(world.today) - monthOf(last.day) < def.roundMonths) {
    return Refusal('roundTooSoon', count: def.roundMonths);
  }
  // Investors buy into the whole company: beside other businesses, at what
  // all of it is worth.
  final worth = holdsSoftwareAlone(world, software.company)
      ? softwareWorth(world, content, def, software).worth
      : companyWorth(world, content, world.companies[software.company.index]);
  final money = roundMoney(worth, command.share);
  if (money <= Money.zero) return const Refusal('nothingToRaise');
  ledger.pay(
    payer: world.elsewhere,
    payerAccount: AccountKind.investments,
    payee: world.companies[software.company.index],
    payeeAccount: AccountKind.equity,
    amount: money,
    reason: EntryReason.fundingRound,
  );
  software
    ..investors = Fx.one - software.stake * (Fx.one - command.share)
    ..rounds.add(
      FundingRound(
        day: world.today,
        money: money,
        share: command.share,
        value: worth,
        series: round.series,
      ),
    );
  return null;
}

Refusal? _acceptSoftwareOffer(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  AcceptSoftwareOffer command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  final offer = software.offer;
  if (offer == null || offer.expires < world.today) {
    return const Refusal('noSoftwareOffer');
  }
  // A rival buys a software company holding nothing else whole; beside
  // other businesses, the software alone.
  if (holdsSoftwareAlone(world, software.company)) {
    sellSoftware(world, content, ledger, software, offer);
  } else {
    sellSoftwareBusiness(world, ledger, software, offer);
  }
  return null;
}

Refusal? _declineSoftwareOffer(
  WorldState world,
  ContentDb content,
  DeclineSoftwareOffer command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  if (software.offer == null) return const Refusal('noSoftwareOffer');
  software.offer = null;
  return null;
}

Refusal? _shutDownSoftware(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  ShutDownSoftware command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  closeSoftware(
    world,
    world.softwareMarket!,
    software,
    SoftwareStatus.closed,
    ledger: ledger,
  );
  return null;
}

/// The most a bid may ask, as times the producer price.
const maxBidTimes = 2;

Refusal? _enlargeFactory(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  EnlargeFactory command,
) {
  final (factory, error) = _ownedFactory(world, command.actor, command.factory);
  if (factory == null) return error;
  final factories = content.factories!;
  if (factory.enlargedOn != null) return const Refusal('factoryEnlarging');
  final next = factory.size + 1;
  if (next >= factories.sizes.length) return const Refusal('factoryLargest');
  if (command.capital.isNegative) return const Refusal('capitalNegative');
  final person = world.persons[command.actor.index];
  final company = world.companies[factory.company.index];
  final (holder, short) = _capitalFrom(world, person, company, command.capital);
  if (short != null) return short;
  final cost =
      (factories.sized(factory.kind, next).buildCost -
              factories.sized(factory.kind, factory.size).buildCost)
          .times(world.macroOf(factory.country).priceIndex);
  final cash =
      company.accounts[AccountKind.cash] + command.capital + command.borrow;
  if (cash < cost) return Refusal('cannotPayFactory', amount: cost);
  final (loan, loanError) = _borrowing(
    world,
    content,
    company,
    person,
    command.borrow,
    command.termMonths,
    spent: identical(holder, person) ? command.capital : Money.zero,
  );
  if (loanError != null) return loanError;
  if (command.capital > Money.zero) {
    injectCapital(ledger, holder, company, command.capital);
  }
  if (loan != null) {
    _lendFor(world, content, ledger, company, person, loan, command.termMonths);
  }
  invest(
    ledger,
    company,
    payee: world.landlords,
    payeeAccount: AccountKind.revenue,
    amount: cost,
    factory: factory.id,
  );
  factory
    ..builtFor += cost
    ..book += cost > Money.zero ? cost : Money.zero
    ..enlargedOn = world.today + factories.sizes[next].buildDays;
  return null;
}

Refusal? _bidTender(WorldState world, ContentDb content, BidTender command) {
  final tender = world.tenders
      .where((t) => t.number == command.tender)
      .firstOrNull;
  if (tender == null) return const Refusal('unknownTender');
  if (tender.status != TenderStatus.open || tender.closes <= world.today) {
    return const Refusal('tenderClosed');
  }
  final (factory, error) = _ownedFactory(world, command.actor, command.factory);
  if (factory == null) return error;
  final price = command.price;
  if (price == null) {
    if (tender.bidFactory == factory.id) {
      tender
        ..bidFactory = null
        ..bidPrice = null;
    }
    return null;
  }
  final product = content.products[tender.product.index];
  final factories = content.factories!;
  if (!kindMakes(factories.kinds[factory.kind.index], product)) {
    return Refusal('factoryDoesNotMake', product: product.id);
  }
  if (!factory.servesCountry(tender.country)) {
    return const Refusal('tenderNotServed');
  }
  if (factoryLead(world, factory, tender.product) < tender.floor) {
    return const Refusal('belowQualityFloor');
  }
  final most = tender.reference.timesInt(maxBidTimes);
  if (price <= Money.zero || price > most) {
    return Refusal('bidRange', amount: most);
  }
  tender
    ..bidFactory = factory.id
    ..bidPrice = price;
  return null;
}

/// The actor's running [number]ed contract, or why not.
(Contract?, Refusal?) _ownedContract(
  WorldState world,
  PersonId actor,
  int number,
) {
  final contract = world.contracts.where((c) => c.number == number).firstOrNull;
  if (contract == null) return (null, const Refusal('unknownContract'));
  final factory = world.factories[contract.factory.index];
  if (world.companies[factory.company.index].owner != actor) {
    return (null, const Refusal('notYourContract'));
  }
  if (contract.ended || contract.ends <= world.today) {
    return (null, const Refusal('contractEnded'));
  }
  return (contract, null);
}

Refusal? _breakContract(
  WorldState world,
  ContentDb content,
  Ledger ledger,
  BreakContract command,
) {
  final sales = content.factories?.sales;
  if (sales == null) return const Refusal('unknownContract');
  final (contract, error) = _ownedContract(
    world,
    command.actor,
    command.contract,
  );
  if (contract == null) return error;
  breakContract(world, content, ledger, sales, contract);
  return null;
}

Refusal? _answerContract(
  WorldState world,
  ContentDb content,
  AnswerContract command,
) {
  final sales = content.factories?.sales;
  if (sales == null) return const Refusal('unknownContract');
  final (contract, error) = _ownedContract(
    world,
    command.actor,
    command.contract,
  );
  if (contract == null) return error;
  final proposal = contract.proposal;
  if (proposal == null) return const Refusal('noRequest');
  if (command.accept) {
    contract
      ..price = proposal
      ..priceIndex = world.macroOf(contract.country).priceIndex
      ..proposal = null
      ..answerBy = null;
  } else {
    retender(world, content, sales, contract, world.today);
  }
  return null;
}

Refusal? _askPrice(WorldState world, ContentDb content, AskPrice command) {
  final factories = content.factories;
  final sales = factories?.sales;
  if (factories == null || sales == null) {
    return const Refusal('unknownContract');
  }
  final (contract, error) = _ownedContract(
    world,
    command.actor,
    command.contract,
  );
  if (contract == null) return error;
  if (command.price <= Money.zero) return const Refusal('amountNotPositive');
  final most = mostAccepted(
    world,
    content,
    factories,
    sales,
    contract,
    world.factories[contract.factory.index],
  );
  if (most != null && command.price > most) {
    return Refusal('priceRefused', amount: most);
  }
  contract
    ..price = command.price
    ..priceIndex = world.macroOf(contract.country).priceIndex
    ..proposal = null
    ..answerBy = null;
  return null;
}

Refusal? _startGeneration(
  WorldState world,
  ContentDb content,
  StartGeneration command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  if (software.status != SoftwareStatus.selling) {
    return const Refusal('notSellingYet');
  }
  if (software.next != null) return const Refusal('generationBuilding');
  if (command.effort <= Fx.zero || command.effort > Fx.one) {
    return const Refusal('effortRange');
  }
  final def = content.software!;
  final current = software.current;
  var generation = 0;
  for (final ip in software.ips) {
    if (ip.generation > generation) generation = ip.generation;
  }
  software
    ..ips.add(
      SoftwareIp(
        generation: generation + 1,
        level: current.level - def.generationGap,
        started: world.today,
      ),
    )
    ..effort = command.effort;
  return null;
}

Refusal? _setGenerationEffort(
  WorldState world,
  ContentDb content,
  SetGenerationEffort command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  if (software.next == null) return const Refusal('noGeneration');
  if (command.effort.isNegative || command.effort > Fx.one) {
    return const Refusal('effortRange');
  }
  software.effort = command.effort;
  return null;
}

SoftwareTender? _tender(WorldState world, int number) {
  for (final tender
      in world.softwareMarket?.tenders ?? const <SoftwareTender>[]) {
    if (tender.number == number) return tender;
  }
  return null;
}

Refusal? _bidSoftwareTender(
  WorldState world,
  ContentDb content,
  BidSoftwareTender command,
) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  final tender = _tender(world, command.tender);
  if (tender == null) return const Refusal('unknownTender');
  final problem = softwareBidProblem(
    world,
    content.software!,
    software,
    tender,
    command.price,
  );
  if (problem != null) return Refusal(problem);
  tender
    ..bidSoftware = software.id
    ..bidPrice = command.price;
  return null;
}

Refusal? _withdrawSoftwareBid(WorldState world, WithdrawSoftwareBid command) {
  final (software, error) = _ownedSoftware(
    world,
    command.actor,
    command.software,
  );
  if (software == null) return error;
  final tender = _tender(world, command.tender);
  if (tender == null) return const Refusal('unknownTender');
  if (!tender.isOpen || tender.bidSoftware != software.id) {
    return const Refusal('noBidThere');
  }
  tender
    ..bidSoftware = null
    ..bidPrice = null;
  return null;
}
