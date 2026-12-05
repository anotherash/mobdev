// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Каналы';

  @override
  String get loginTitle => 'Вход';

  @override
  String get username => 'Имя пользователя';

  @override
  String get password => 'Пароль';

  @override
  String get login => 'Войти';

  @override
  String get logout => 'Выйти';

  @override
  String get channels => 'Каналы';

  @override
  String get messages => 'Сообщения';

  @override
  String get refresh => 'Обновить';

  @override
  String get retry => 'Повторить';

  @override
  String get send => 'Отправить';

  @override
  String get messageHint => 'Сообщение';

  @override
  String get loadOlder => 'Загрузить предыдущие';

  @override
  String get emptyChannels => 'Каналов пока нет';

  @override
  String get emptyMessages => 'Сообщений пока нет';

  @override
  String get chooseChannel => 'Выберите канал';

  @override
  String get networkError => 'Не удалось связаться с сервером';

  @override
  String get serverError => 'Сервис временно недоступен';

  @override
  String get authError => 'Неверный логин или пароль';

  @override
  String get sending => 'Отправляется…';

  @override
  String get sent => 'Отправлено';

  @override
  String get sendFailed => 'Не удалось подтвердить отправку';

  @override
  String get retryWarning =>
      'Сообщение могло быть доставлено. Повторная отправка может создать копию.';

  @override
  String get retryAnyway => 'Отправить повторно';

  @override
  String get restoreText => 'Вернуть текст';

  @override
  String get cancel => 'Отмена';

  @override
  String get imageError => 'Не удалось загрузить изображение';

  @override
  String get imageRetry => 'Повторить загрузку';

  @override
  String get back => 'Назад';

  @override
  String get loginRequired => 'Войдите, чтобы продолжить';

  @override
  String get sessionExpired => 'Сессия завершена. Войдите снова';

  @override
  String get user => 'Пользователь';

  @override
  String get draftRestored => 'Черновик восстановлен';

  @override
  String get picture => 'Изображение';

  @override
  String get storageError => 'Не удалось сохранить данные на устройстве';

  @override
  String get savedChannels => 'Показан сохранённый список каналов';

  @override
  String get cacheWriteFailed => 'Не удалось сохранить список каналов';

  @override
  String get cachedHistory => 'Показана сохранённая переписка';

  @override
  String get neverLoaded => 'Этот чат ещё не загружен';

  @override
  String get fullImageOffline =>
      'Для загрузки полной картинки нужен интернет. Проверьте соединение';

  @override
  String get historyWriteError => 'Не удалось сохранить историю';

  @override
  String get newMessages => 'Новые сообщения';

  @override
  String get enableAlerts => 'Включить уведомления';

  @override
  String get disableAlerts => 'Отключить уведомления';

  @override
  String get mute => 'Включить тихий режим канала';

  @override
  String get unmute => 'Выключить тихий режим канала';

  @override
  String get alertDenied =>
      'Уведомления отключены. Разрешение можно выдать в настройках Android.';

  @override
  String get queued => 'В очереди';

  @override
  String get editQueued => 'Изменить';

  @override
  String get saveQueued => 'Сохранить';

  @override
  String get removeQueued => 'Убрать из очереди';

  @override
  String get queueWarning =>
      'Проверьте переписку: сервер мог принять сообщение. Удаление из очереди сохранит возможную копию на сервере.';
}
