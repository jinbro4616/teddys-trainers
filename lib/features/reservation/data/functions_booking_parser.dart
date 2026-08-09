import 'package:cloud_functions/cloud_functions.dart';

import '../../../core/error/app_exception.dart';
import '../domain/booking_parser.dart';

/// Calls the `parseBooking` Callable Function, which is the only place the
/// Anthropic API key exists. The app never talks to a model directly — a key
/// shipped inside the binary is a key anyone can read out of it.
///
/// The Function returns a closed shape (`sessions` + a `status` enum), so this
/// class validates defensively and refuses anything it does not recognise
/// rather than passing unknown data up into the booking flow.
class FunctionsBookingParser implements BookingParser {
  const FunctionsBookingParser(this._functions);

  final FirebaseFunctions _functions;

  @override
  Future<BookingParseResult> parse({
    required String gymId,
    required String text,
  }) async {
    final Object? data;
    try {
      final response = await _functions
          .httpsCallable('parseBooking')
          .call<Object?>({'gymId': gymId, 'text': text});
      data = response.data;
    } on FirebaseFunctionsException catch (error) {
      throw switch (error.code) {
        'resource-exhausted' => const BookingQuotaExceededException(),
        // The Function refuses members who have not registered this gym.
        'permission-denied' => const MembershipNotFoundException(),
        _ => const BookingParserUnavailableException(),
      };
    } on Exception {
      throw const BookingParserUnavailableException();
    }

    if (data is! Map) throw const BookingParserUnavailableException();

    final status = _statusOf(data['status']);
    if (status != BookingParseStatus.ok) {
      return BookingParseResult.rejected(status);
    }
    return BookingParseResult.ok(_slotsOf(data['sessions']));
  }

  /// An unrecognised status means the Function and the app have drifted apart.
  /// Failing loudly beats guessing at what the server meant.
  static BookingParseStatus _statusOf(Object? raw) {
    return switch (raw) {
      'ok' => BookingParseStatus.ok,
      'no_match' => BookingParseStatus.noMatch,
      'ambiguous' => BookingParseStatus.ambiguous,
      'out_of_scope' => BookingParseStatus.outOfScope,
      _ => throw const BookingParserUnavailableException(),
    };
  }

  static List<ParsedSlot> _slotsOf(Object? raw) {
    if (raw is! List) return const [];

    final slots = <ParsedSlot>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final dateKey = entry['dateKey'];
      final classTimeId = entry['classTimeId'];
      if (dateKey is! String || classTimeId is! String) continue;
      slots.add(ParsedSlot(dateKey: dateKey, classTimeId: classTimeId));
    }
    return slots;
  }
}
