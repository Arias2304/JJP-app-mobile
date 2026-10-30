import 'app_exception.dart';
import 'app_error_mapper.dart';

abstract final class FirebaseErrorMapper {
  static AppException auth(Object error) => AppErrorMapper.map(error);
}
