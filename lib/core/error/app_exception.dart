/// Every failure the user can actually cause or observe, with the Korean copy
/// the UI shows. Keeping the message on the exception means the presentation
/// layer never has to switch on error types.
sealed class AppException implements Exception {
  const AppException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

// --- Membership -------------------------------------------------------------

class MembershipNotFoundException extends AppException {
  const MembershipNotFoundException()
      : super('등록된 수강권이 없습니다. 센터를 먼저 등록해 주세요.');
}

class MembershipExpiredException extends AppException {
  const MembershipExpiredException() : super('수강권이 만료되었습니다.');
}

class NoRemainingCountException extends AppException {
  const NoRemainingCountException() : super('남은 수강 횟수가 없습니다.');
}

class GymAlreadyRegisteredException extends AppException {
  const GymAlreadyRegisteredException() : super('이미 등록된 센터입니다.');
}

// --- Reservation ------------------------------------------------------------

class SessionFullException extends AppException {
  const SessionFullException() : super('정원이 모두 찼습니다.');
}

class SessionClosedException extends AppException {
  const SessionClosedException() : super('이미 지난 수업은 예약할 수 없습니다.');
}

class AlreadyReservedException extends AppException {
  const AlreadyReservedException() : super('이미 예약한 수업입니다.');
}

class ReservationNotFoundException extends AppException {
  const ReservationNotFoundException() : super('예약 내역을 찾을 수 없습니다.');
}

// --- Booking by voice -------------------------------------------------------

/// The parser is unreachable — the Cloud Function is not deployed, offline, or
/// erroring. The rest of the booking screen keeps working without it.
class BookingParserUnavailableException extends AppException {
  const BookingParserUnavailableException()
      : super('말로 예약하기를 사용할 수 없습니다. 잠시 후 다시 시도해 주세요.');
}

/// Per-member daily cap, enforced server-side so a stolen endpoint cannot be
/// used as a free language model.
class BookingQuotaExceededException extends AppException {
  const BookingQuotaExceededException()
      : super('오늘은 말로 예약하기를 더 사용할 수 없습니다.');
}

// --- Auth -------------------------------------------------------------------

class AuthCancelledException extends AppException {
  const AuthCancelledException() : super('로그인이 취소되었습니다.');
}

class AuthFailedException extends AppException {
  const AuthFailedException([String? detail])
      : super(detail ?? '로그인에 실패했습니다. 잠시 후 다시 시도해 주세요.');
}

/// Kakao sign-in needs a Cloud Functions custom-token exchange, which is out of
/// scope for now. The button stays visible but reports this.
class ProviderNotSupportedException extends AppException {
  const ProviderNotSupportedException(String provider)
      : super('$provider 로그인은 아직 지원되지 않습니다.');
}

// --- Fallback ---------------------------------------------------------------

class UnknownAppException extends AppException {
  const UnknownAppException([String? detail])
      : super(detail ?? '알 수 없는 오류가 발생했습니다.');
}

/// Maps anything thrown into user-facing Korean copy.
String messageOf(Object error) {
  if (error is AppException) return error.message;
  return '알 수 없는 오류가 발생했습니다.';
}
