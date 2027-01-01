import 'package:url_launcher/url_launcher.dart';

import '../../core/formatters.dart';
import '../../domain/models/shop_models.dart';
import '../../domain/models/transaction_models.dart';

class WhatsAppService {
  const WhatsAppService._();

  static String buildBillText({
    required Shop shop,
    required SaleRecord sale,
  }) {
    final buf = StringBuffer()
      ..writeln('*${shop.name}*')
      ..writeln('Bill: ${sale.orderNo}')
      ..writeln('Date: ${formatDateTime(sale.saleTime)}');

    if (sale.customerNameSnapshot != null &&
        sale.customerNameSnapshot!.trim().isNotEmpty) {
      buf.writeln('Customer: ${sale.customerNameSnapshot}');
    }
    if (sale.isReversed) {
      buf.writeln('STATUS: REVERSED');
    }

    buf.writeln('--------------------------');
    for (final line in sale.lines) {
      buf.writeln(
        '${line.itemNameSnapshot} (${line.enteredQty} ${line.uomCodeSnapshot}) = ${formatInr(line.finalLinePaise)}',
      );
      if (line.breakdown.isNotEmpty) {
        for (final b in line.breakdown) {
          buf.writeln(
            '  ${b.count} x ${b.label} @ ${formatInr(b.unitPackPricePaise)} = ${formatInr(b.lineTotalPaise)}',
          );
        }
      } else if (line.isManualPrice) {
        buf.writeln('  (Manual price)');
      }
    }
    buf
      ..writeln('--------------------------')
      ..writeln('Subtotal: ${formatInr(sale.subtotalPaise)}');

    if (sale.discountPaise > 0) {
      buf.writeln('Discount: -${formatInr(sale.discountPaise)}');
    }
    buf
      ..writeln('*Final Total: ${formatInr(sale.finalTotalPaise)}*')
      ..writeln('Collected: ${formatInr(sale.collectedPaise)}');

    final diff = sale.finalTotalPaise - sale.collectedPaise;
    if (diff > 0) {
      buf.writeln('Balance Due: ${formatInr(diff)}');
    } else if (diff < 0) {
      buf.writeln('Advance Added: ${formatInr(-diff)}');
    }
    buf.writeln('Thank you!');
    return buf.toString();
  }

  /// Opens WhatsApp with a pre-filled bill message for the worker to review and send.
  static Future<bool> openWhatsAppShare({
    required String message,
    String? phone,
  }) async {
    final cleanedPhone = phone?.replaceAll(RegExp(r'[^0-9]'), '');
    final encoded = Uri.encodeComponent(message);

    final waScheme = cleanedPhone != null && cleanedPhone.length >= 10
        ? Uri.parse('whatsapp://send?phone=$cleanedPhone&text=$encoded')
        : Uri.parse('whatsapp://send?text=$encoded');

    if (await canLaunchUrl(waScheme)) {
      return launchUrl(waScheme, mode: LaunchMode.externalApplication);
    }

    final webUri = cleanedPhone != null && cleanedPhone.length >= 10
        ? Uri.parse('https://wa.me/$cleanedPhone?text=$encoded')
        : Uri.parse('https://wa.me/?text=$encoded');
    return launchUrl(webUri, mode: LaunchMode.externalApplication);
  }
}
