import '../accounting/ledger.dart';
import '../content/software_def.dart';
import '../core/calendar.dart';
import '../core/fx.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../core/rng.dart';
import '../core/safe_int.dart';
import '../state/licences.dart';
import '../state/orders.dart';
import '../state/software.dart';
import '../state/software_rules.dart';
import '../state/world_state.dart';
import 'events.dart';
import 'settlement.dart';
import 'tick_system.dart';

/// Entity keys within [RngStream.software] for licence offers, apart from
/// the software system's and start-ups'.
const _offerKeys = 5000000;

/// Licences of IP between the players' software and rivals (see
/// [SoftwareLicensingDef]). On the first of the month, offers not
/// answered lapse, licences past their term end, royalties for the month
/// are paid, and rivals well behind a player's software may ask to license
/// one of its IPs: the cheapest that lifts them [SoftwareLicensingDef.minGain]
/// or more, at a royalty set by how far it lifts them.
abstract final class Licences {
  static void month(
    WorldState world,
    TickContext context,
    SoftwareDef def,
    SoftwareLicensingDef licensing,
    SoftwareMarket market,
  ) {
    final day = context.day;
    final ledger = context.ledger;
    for (final licence in market.licences) {
      final software = world.software[licence.software.index];
      final rival = market.rivals[licence.rival.index];
      final gone =
          !software.running ||
          !world.companies[software.company.index].isActive ||
          rival.status == RivalStatus.folded;
      switch (licence.status) {
        case LicenceStatus.offered when gone || licence.expires < day:
          licence.status = LicenceStatus.lapsed;
        case LicenceStatus.running
            when gone || (licence.ends != null && !(licence.ends! > day)):
          licence.status = LicenceStatus.ended;
          context.events.add(
            LicenceEnded(number: licence.number, software: licence.software),
          );
        case LicenceStatus.running:
          final company = world.companies[software.company.index];
          if (licence.outward) {
            final royalty = rivalMonthRevenue(
              world,
              def,
              rival,
            ).times(licence.royalty);
            if (royalty > Money.zero) {
              ledger.pay(
                payer: world.elsewhere,
                payerAccount: AccountKind.spending,
                payee: company,
                payeeAccount: AccountKind.revenue,
                amount: royalty,
                reason: EntryReason.royalty,
              );
              licence.paid += royalty;
            }
          } else {
            final royalty = softwareRevenue(
              world,
              def,
              software,
            ).times(licence.royalty);
            if (royalty > Money.zero) {
              bill(
                ledger,
                company,
                AccountKind.spending,
                Payable(
                  creditor: world.elsewhere.partyRef,
                  creditorAccount: AccountKind.revenue,
                  reason: EntryReason.royalty,
                  amount: royalty,
                  due: day,
                ),
              );
              licence.paid += royalty;
            }
          }
        default:
      }
    }
    for (final software in world.software) {
      if (software.status != SoftwareStatus.selling ||
          !world.companies[software.company.index].isActive) {
        continue;
      }
      for (final rival in market.rivals) {
        if (rival.field != software.field ||
            rival.rest ||
            !rival.selling ||
            market.licences.any(
              (licence) =>
                  licence.outward &&
                  licence.software == software.id &&
                  licence.rival == rival.id &&
                  (licence.running || licence.status == LicenceStatus.offered),
            )) {
          continue;
        }
        final revenue = rivalMonthRevenue(world, def, rival);
        if (revenue <= Money.zero) continue;
        final ip = licensableIp(market, licensing, software, rival);
        if (ip == null) continue;
        final rng = context.rng(
          RngStream.software,
          _offerKeys + software.id.index * 10000 + rival.id.index,
        );
        if (rng.nextFx() >= licensing.chance) continue;
        final level = ip.level - licensing.gap;
        final royalty = licenceRoyalty(licensing, level - rival.level);
        final number = market.licences.length;
        market.licences.add(
          SoftwareLicence(
            number: number,
            outward: true,
            software: software.id,
            generation: ip.generation,
            rival: rival.id,
            royalty: royalty,
            price: ip.status == IpStatus.retired
                ? revenue.times(royalty).timesInt(12 * licensing.years)
                : Money.zero,
            level: level,
            offered: day,
            expires: day + licensing.offerDays,
          ),
        );
        context.events.add(
          LicenceOffered(number: number, software: software.id),
        );
        // One offer a month for each product.
        break;
      }
    }
  }
}

/// The royalty a licence lifting its licensee [gain] in level asks:
/// [SoftwareLicensingDef.perPoint] for each point, at most
/// [SoftwareLicensingDef.maxRoyalty].
Fx licenceRoyalty(SoftwareLicensingDef licensing, Fx gain) {
  final points = gain.timesInt(100);
  final royalty = Fx.raw(
    mulDivRound(licensing.perPoint.raw, points.raw, Fx.scale),
  );
  return royalty > licensing.maxRoyalty ? licensing.maxRoyalty : royalty;
}

/// The IP of [software]'s that [rival] would ask to license: of those in
/// use or retired, and not sold, the one at the lowest level that still
/// lifts it [SoftwareLicensingDef.minGain] or more; null if none does.
SoftwareIp? licensableIp(
  SoftwareMarket market,
  SoftwareLicensingDef licensing,
  Software software,
  SoftwareRival rival,
) {
  SoftwareIp? best;
  for (final ip in software.ips) {
    if (ip.status == IpStatus.building) continue;
    if (ipSold(market, software.id, ip.generation)) continue;
    if (ip.level - licensing.gap - rival.level < licensing.minGain) continue;
    if (best == null || ip.level < best.level) best = ip;
  }
  return best;
}

/// Whether [software]'s IP of [generation] was sold outright.
bool ipSold(SoftwareMarket market, SoftwareId software, int generation) =>
    market.licences.any(
      (licence) =>
          licence.outward &&
          licence.software == software &&
          licence.generation == generation &&
          licence.status == LicenceStatus.sold,
    );

/// Lifts [rival]'s product to [level], if it is below, on an IP new to it
/// from [day]: a licence granted or an IP bought.
void liftRival(SoftwareDef def, SoftwareRival rival, Fx level, Day day) {
  if (rival.level >= level) return;
  rival
    ..level = level
    ..ipSince = day
    ..renewsOn = renewalDay(def, rival.field, day, const Fx.raw(5000));
}
