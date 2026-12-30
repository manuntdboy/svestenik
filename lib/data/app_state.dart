import 'dart:async';
import 'dart:convert' show jsonDecode;
import 'dart:typed_data';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';
import 'home_widgets.dart';
import 'web_push.dart';
import 'notifier.dart';
import 'push.dart';
import 'updater.dart';
import '../screens/privacy.dart' show kPrivacyVersion;
import '../widgets/whats_new.dart' show buildNumber;

/// Адрес и публичен ключ на Supabase. Подават се при изграждането
/// (--dart-define) от GitHub Secrets.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

const _kSignupSrc = 'signup_source';

/// Сайтът е отворен от „Свали Кайрос“ с ?src=…&r=… – пазим го до регистрацията.
Future<void> rememberSignupSource(String? src, String? r) async {
  if (src == null || !RegExp(r'^[a-z:0-9_-]{1,40}$').hasMatch(src)) return;
  try {
    final sp = await SharedPreferences.getInstance();
    if (sp.getString(_kSignupSrc) != null) return;
    final ref = r != null && RegExp(r'^[0-9a-f-]{36}$').hasMatch(r) ? r : '';
    await sp.setString(_kSignupSrc, '$src|$ref');
  } catch (_) {}
}
const supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
bool get supabaseConfigured => supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

/// Грешка с текст за потребителя.
const kSuspendedText = 'Профилът е временно спрян. Свържете се с председателя на храма.';

class AppError implements Exception {
  final String message;
  AppError(this.message);
  @override
  String toString() => message;
}

/// Цялото състояние на приложението. Данните са в Supabase; тук се пази
/// копие в паметта, за да са екраните бързи. Правилата кой какво вижда
/// се спазват от самата база (RLS), не от приложението.
class AppState extends ChangeNotifier {
  static const _kChurch = 'current_church';
  static const _kPrimary = 'primary_church';
  /// При първото зареждане след старт – отваряме основния храм.
  bool _openPrimary = true;
  static const _kTheme = 'theme_mode';
  static const _kTextScale = 'text_scale';
  static const _kStartTab = 'start_tab';
  static const _kStartMetro = 'start_metro';
  static const _kRemember = 'remember_me';
  static const _kLastUser = 'last_username';

  late SharedPreferences _prefs;
  SupabaseClient get _db => _bgClient ?? Supabase.instance.client;

  /// Фоново обновяване за уиджетите (известие, докато Кайрос е затворен):
  /// собствен клиент без запис на сесията и без подновяване на ключа, за да
  /// не се разминава с приложението.
  static SupabaseClient? _bgClient;
  bool _bg = false;

  static Future<void> backgroundWidgets() async {
    if (!supabaseConfigured) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString('sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token');
    if (raw == null) return;
    final exp = (jsonDecode(raw) as Map)['expires_at'];
    // Изтекла сесия не подновяваме тук – уиджетът ще се обнови при отваряне.
    if (exp is! int ||
        DateTime.fromMillisecondsSinceEpoch(exp * 1000).isBefore(DateTime.now().add(const Duration(minutes: 2)))) {
      return;
    }
    final client = SupabaseClient(supabaseUrl, supabasePublishableKey,
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    try {
      await client.auth.recoverSession(raw);
      _bgClient = client;
      final s = AppState().._bg = true;
      s._prefs = prefs;
      s.currentChurchId = prefs.getString(_kPrimary) ?? prefs.getString(_kChurch);
      await s.refresh();
    } finally {
      _bgClient = null;
      await client.dispose();
    }
  }
  StreamSubscription<AuthState>? _authSub;

  final List<AppUser> _profiles = [];
  final List<Diocese> _dioceses = [];
  final List<Vicariate> _vicariates = [];
  final List<StaffEntry> _staff = [];
  final List<MetroMessage> _metroMsgs = [];
  final Map<String, DateTime> _metroReads = {}; // нишка ('c' или id) → прочетено до
  List<Map<String, dynamic>> metroPeople = []; // администрацията (за чата)
  final List<MetroCall> _calls = [];
  final List<MetroEvent> _metroEvents = [];
  final List<MetroNote> _metroNotes = [];
  /// Изгледът за тази сесия („Към храма“ / „Митрополия“); null – по избора
  /// в профила („Започвам от“), а без избор – митрополитът от митрополията,
  /// останалите от храма.
  bool? metroMode;

  /// „Започвам от“ – Митрополия (true) или Храм (false); null – не е избрано.
  bool? startMetro;
  final List<Church> _churches = [];
  final List<Membership> _members = [];
  final List<ChurchEvent> _events = [];
  final List<LeaveRequest> _leaves = [];
  final List<CashEntry> _cash = [];
  final Map<String, CashSettings> _cashSettings = {};
  final List<CashPeriod> _periods = [];
  final List<CashBankStatement> _bankStatements = [];
  final List<CashCategory> _cashCats = [];
  final List<CashChange> _cashChanges = [];
  final List<CashHander> _handers = [];
  final List<StockMove> _stock = [];
  final List<StockAudit> _audits = [];
  final List<Duty> _duties = [];
  final List<DutySwap> _swaps = [];
  final List<Announcement> _announcements = [];
  final List<ChatMessage> _chat = [];
  final Map<String, DateTime> _chatReads = {}; // "church|thread" → прочетено до (моите)
  final Map<String, DateTime> _chatSeen = {}; // "user|church|thread" → прочетено до (на колегите)
  final List<(String user, String church, String thread)> _chatMutes = [];
  /// Създателят е включил чата за всички.
  bool chatEnabledGlobal = false;
  final Set<String> _announcementsSeen = {};
  /// Най-старата версия, която създателят още приема (0 = без напомняне).
  int minBuild = 0;
  final Map<String, int> _stockMin = {};
  final Set<String> _stockHidden = {}; // 'храм|артикул' – изключени от склада
  final Set<String> _stockShown = {}; // изрично включени (за артикулите, изключени по подразбиране)
  final Map<String, double> _stockPrice = {};
  // Потвърждения за Архиерейска Литургия: събитие → (свещеник → кога).
  final Map<String, Map<String, DateTime>> _confirmations = {};

  /// Последното състояние от сървъра по номер на събитие – за да знаем
  /// какво се е променило при запис (формулярът променя обекта на място).
  final Map<String, Map<String, dynamic>> _rows = {};

  StreamSubscription<String>? _tokenSub;
  String? _pushToken;

  AppUser? currentUser;
  String? currentChurchId;
  ThemeMode themeMode = ThemeMode.system;
  double textScale = 1.0;

  /// „Запомни ме“: ако е изключено, при следващо отваряне се иска вход.
  bool rememberMe = true;

  /// Последното потребителско име (попълва се на екрана за вход).
  String lastUsername = '';

  /// Моят личен профил и снимката ми (зареждат се отделно).
  ProfileDetails myDetails = ProfileDetails();
  Uint8List? myPhoto;

  /// true докато се зареждат данните след вход или стартиране.
  bool loading = false;

  /// Профилът на създателя (решава сървърът) – отключва „Кайрос в числа“.
  bool isCreator = false;

  /// Текст, ако последното обновяване от сървъра не е успяло.
  String? syncError;

  /// Кога за последно са заредени данните успешно (лентата долу на компютъра).
  DateTime? lastSyncAt;

  final _rnd = Random.secure();

  // ------------------------------------------------------------------
  // Стартиране
  // ------------------------------------------------------------------
  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    themeMode = ThemeMode.values[_prefs.getInt(_kTheme) ?? 0];
    textScale = _prefs.getDouble(_kTextScale) ?? 1.0;
    startHome = _prefs.getBool(_kStartTab) ?? false;
    startMetro = _prefs.getBool(_kStartMetro);
    // Основният храм (ако е отбелязан) печели пред последно отворения.
    currentChurchId = _prefs.getString(_kPrimary) ?? _prefs.getString(_kChurch);
    rememberMe = _prefs.getBool(_kRemember) ?? true;
    lastUsername = rememberMe ? (_prefs.getString(_kLastUser) ?? '') : '';

    _authSub = _db.auth.onAuthStateChange.listen((data) {
      if (data.event == AuthChangeEvent.signedOut && currentUser != null) {
        _clear();
        notifyListeners();
      }
    });

    // Без „Запомни ме“ сесията от предишното отваряне не се ползва.
    if (_db.auth.currentSession != null && !rememberMe) {
      try {
        await _db.auth.signOut(scope: SignOutScope.local);
      } catch (_) {}
    }

    if (_db.auth.currentSession != null) {
      loading = true;
      // Не чакаме: екранът показва „зареждане“, докато дойдат данните.
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _tokenSub?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  void _clear() {
    _staff.clear();
    _metroMsgs.clear();
    _metroReads.clear();
    _calls.clear();
    _metroEvents.clear();
    _metroNotes.clear();
    metroPeople = [];
    metroMode = null;
    mustChangePassword = false;
    isCreator = false;
    _versionAt = null;
    currentUser = null;
    myDetails = ProfileDetails();
    myPhoto = null;
    _myPhotoStamp = null;
    _cash.clear();
    _cashSettings.clear();
    _periods.clear();
    _bankStatements.clear();
    _cashCats.clear();
    _cashChanges.clear();
    _handers.clear();
    _stock.clear();
    _audits.clear();
    _duties.clear();
    _announcements.clear();
    _chat.clear();
    _chatReads.clear();
    _chatSeen.clear();
    _chatMutes.clear();
    _announcementsSeen.clear();
    _swaps.clear();
    _stockMin.clear();
    _stockPrice.clear();
    _details.clear();
    _photos.clear();
    _photoStamp.clear();
    _profiles.clear();
    _churches.clear();
    _members.clear();
    _events.clear();
    _leaves.clear();
    syncError = null;
  }

  /// Изтегля наново профила, храмовете, членовете и събитията.
  Future<void> refresh() async {
    final authUser = _db.auth.currentUser;
    if (authUser == null) {
      loading = false;
      notifyListeners();
      return;
    }
    try {
      if (_dioceses.isEmpty) await loadPlaces();
      final results = await Future.wait([
        _db.from('profiles').select(),
        _db.from('churches').select(),
        _db.from('church_members').select(),
        _db.from('events').select().order('starts_at'),
        _db.from('leave_requests').select().order('start_date'),
        _db.from('event_confirmations').select(),
        _db.from('cash_entries').select(),
        _db.from('cash_settings').select(),
        _db.from('cash_periods').select(),
        _db.from('stock_moves').select(),
        _db.from('stock_thresholds').select(),
        _db.from('stock_audits').select(),
        _db.from('duties').select().order('start_date'),
        _db.from('duty_swaps').select().order('created_at'),
        _db.from('stock_prices').select(),
        _db.from('announcements').select().order('created_at'),
        _db.from('announcement_seen').select('announcement_id').eq('user_id', authUser.id),
        _db.from('app_config').select(),
        _db.from('chat_messages').select().order('created_at', ascending: true),
        _db.from('chat_reads').select(),
        _db.from('chat_mutes').select(),
        _db.from('diocese_staff').select(),
        _db.from('metro_messages').select().order('created_at', ascending: true),
        _db.from('metro_reads').select().eq('user_id', authUser.id),
        _db
            .from('metro_calls')
            .select()
            .gte('created_at', DateTime.now().toUtc().subtract(const Duration(days: 1)).toIso8601String())
            .order('created_at'),
        _db
            .from('metro_events')
            .select()
            .gte('starts_at', DateTime.now().toUtc().subtract(const Duration(days: 60)).toIso8601String())
            .order('starts_at'),
        _db
            .from('metro_notes')
            .select()
            .gte('day', DateFormat('yyyy-MM-dd').format(DateTime.now().subtract(const Duration(days: 400))))
            .order('day')
            .order('created_at'),
        _db.from('metro_note_assignees').select(),
        _db.from('cash_bank_statements').select().order('month'),
        _db.from('cash_categories').select().order('created_at'),
        _db.from('cash_entry_changes').select().order('changed_at'),
        _db.from('cash_handers').select().order('name'),
      ]);
      _staff
        ..clear()
        ..addAll(results[21].map(StaffEntry.fromRow).whereType<StaffEntry>());
      _metroMsgs
        ..clear()
        ..addAll(results[22].map(MetroMessage.fromRow));
      _calls
        ..clear()
        ..addAll(results[24].map(MetroCall.fromRow));
      _metroEvents
        ..clear()
        ..addAll(results[25].map(MetroEvent.fromRow));
      final assignees = <String, List<MetroAssignee>>{};
      for (final r in results[27]) {
        (assignees[r['note_id'] as String] ??= []).add(MetroAssignee.fromRow(r));
      }
      _metroNotes
        ..clear()
        ..addAll(results[26].map((r) => MetroNote.fromRow(r, assignees[r['id']] ?? const [])));
      _metroReads
        ..clear()
        ..addEntries(results[23].map((r) =>
            MapEntry(r['thread'] as String, DateTime.parse(r['read_at'] as String).toLocal())));
      _profiles
        ..clear()
        ..addAll(results[0].map((r) => AppUser.fromRow(r,
            email: r['id'] == authUser.id ? (authUser.email ?? '') : '')));
      _churches
        ..clear()
        ..addAll(results[1].map(Church.fromRow));
      _members
        ..clear()
        ..addAll(results[2].map(Membership.fromRow));
      _events
        ..clear()
        ..addAll(results[3].map(ChurchEvent.fromRow));
      _leaves
        ..clear()
        ..addAll(results[4].map(LeaveRequest.fromRow));
      _cash
        ..clear()
        ..addAll(results[6].map(CashEntry.fromRow));
      _cashSettings
        ..clear()
        ..addEntries(results[7].map((r) => MapEntry(r['church_id'] as String, CashSettings.fromRow(r))));
      _periods
        ..clear()
        ..addAll(results[8].map(CashPeriod.fromRow));
      _bankStatements
        ..clear()
        ..addAll(results[28].map(CashBankStatement.fromRow));
      _cashCats
        ..clear()
        ..addAll(results[29].map(CashCategory.fromRow));
      _cashChanges
        ..clear()
        ..addAll(results[30].map(CashChange.fromRow));
      _handers
        ..clear()
        ..addAll(results[31].map(CashHander.fromRow));
      _stock
        ..clear()
        ..addAll(results[9].map(StockMove.fromRow));
      _audits
        ..clear()
        ..addAll(results[11].map(StockAudit.fromRow));
      _duties
        ..clear()
        ..addAll(results[12].map(Duty.fromRow));
      _swaps
        ..clear()
        ..addAll(results[13].map(DutySwap.fromRow));
      _announcements
        ..clear()
        ..addAll(results[15].map(Announcement.fromRow));
      _announcementsSeen
        ..clear()
        ..addAll(results[16].map((r) => r['announcement_id'] as String));
      minBuild = results[17].isEmpty ? 0 : ((results[17].first['min_build'] as num?)?.toInt() ?? 0);
      chatEnabledGlobal = results[17].isNotEmpty && results[17].first['chat_enabled'] == true;
      _chat
        ..clear()
        ..addAll(results[18].map(ChatMessage.fromRow));
      _setChatReads(results[19], authUser.id);
      _chatMutes
        ..clear()
        ..addAll(results[20].map((r) => (r['user_id'] as String, r['church_id'] as String, r['thread'] as String)));
      _stockPrice.clear();
      for (final r in results[14]) {
        _stockPrice['${r['church_id']}|${r['item']}'] = (r['price'] as num).toDouble();
      }
      _stockMin.clear();
      _stockHidden.clear();
      _stockShown.clear();
      for (final r in results[10]) {
        final it = StockItem.fromCode(r['item'] as String?);
        if (it == null) continue;
        final k = '${r['church_id']}|${it.code}';
        if (r['min_qty'] != null) _stockMin[k] = (r['min_qty'] as num).toInt();
        if (r['hidden'] == true) _stockHidden.add(k);
        if (r['hidden'] == false) _stockShown.add(k);
      }
      _confirmations.clear();
      for (final r in results[5]) {
        (_confirmations[r['event_id'] as String] ??= {})[r['user_id'] as String] =
            DateTime.parse(r['confirmed_at'] as String).toLocal();
      }
      _rows
        ..clear()
        ..addEntries(results[3].map((r) => MapEntry(r['id'] as String, r)));

      currentUser = _profiles.where((p) => p.id == authUser.id).firstOrNull;
      final prim = currentUser?.primaryChurch;
      if (prim == null) {
        unawaited(_prefs.remove(_kPrimary));
      } else {
        unawaited(_prefs.setString(_kPrimary, prim));
        if (_openPrimary && myChurches.any((c) => c.id == prim)) currentChurchId = prim;
      }
      _openPrimary = false;
      if (currentChurchId == null || !myChurches.any((c) => c.id == currentChurchId)) {
        currentChurchId = myChurches.firstOrNull?.id;
      }
      syncError = null;
      lastSyncAt = DateTime.now();
      if (_bg) {
        await HomeWidgets.publish(this, background: true);
        return;
      }
      unawaited(_loadDetails());
      unawaited(rescheduleReminders());
      // Докато профилът е спрян, сървърът е изтрил телефона – след пускане
      // трябва да се запише наново, без да чакаме рестарт.
      if (currentUser?.suspended == true) _pushToken = null;
      unawaited(_registerPush());
      unawaited(Updater.i.check());
      unawaited(_reportVersion());
      unawaited(_checkCreator());
      unawaited(_checkPassword());
    } catch (e) {
      debugPrint('Обновяването не успя: $e');
      syncError = 'Няма връзка със сървъра. Показват се последните заредени данни.';
      // Ако профилът още не е зареден, поне да не стоим на „зареждане“.
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  String _uuid() {
    final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Превежда грешките от сървъра на разбираем език.
  String _friendly(Object e) {
    final text = switch (e) {
      PostgrestException(:final message) => message,
      AuthException(:final message) => message,
      FunctionException(:final details) => details.toString(),
      _ => e.toString(),
    };
    final t = text.toLowerCase();
    if (t.contains('invalid_code')) return 'Няма храм с този код.';
    if (t.contains('wrong_pin')) return 'Грешен ПИН.';
    if (t.contains('pin_locked')) return 'Твърде много грешни опити. Опитайте след 15 минути.';
    if (t.contains('bad_pin')) return 'ПИН-ът е от 4 до 6 цифри.';
    if (t.contains('reauth_needed')) return 'Влезте отново с паролата и опитайте пак.';
    if (t.contains('assignee_on_leave')) return 'Свещеникът е в почивка в този ден.';
    if (t.contains('not_pending')) return 'Това вече е решено от някой друг. Обновете.';
    if (t.contains('not_declined')) return 'Отказът вече е решен.';
    if (t.contains('bad_substitute')) return 'Изберете свещеник от храма.';
    if (t.contains('no_offer')) return 'Предложението вече не е активно.';
    if (t.contains('already_chair')) return 'Вие вече сте председател.';
    if (t.contains('need_chair')) return 'Първо изберете друг председател на храма.';
    if (t.contains('no_people')) return 'Изберете поне един човек.';
    if (t.contains('bad_dates')) return 'Проверете датата и часа.';
    if (t.contains('not_member')) return 'Не сте член на този храм.';
    if (t.contains('members_other_diocese')) return 'В храма има хора от друга епархия – първо сменете тяхната епархия.';
    if (t.contains('other_diocese')) {
      return 'Този храм е в друга епархия. Ако сте избрали грешна епархия при регистрацията, '
          'свържете се със създателя на Кайрос – само той може да я смени.';
    }
    if (t.contains('user_not_found')) return 'Няма такова потребителско име.';
    if (t.contains('no_diocese')) return 'Човекът няма избрана епархия – първо я задайте.';
    if (t.contains('is_chair')) return 'Човекът е председател на храм в старата епархия – първо сменете председателя.';
    if (t.contains('name_taken')) return 'Такава околия вече има.';
    if (t.contains('bad_name')) return 'Въведете име.';
    if (t.contains('bad_bulstat')) return 'Булстатът трябва да е 9 или 13 цифри.';
    if (t.contains('address_too_long')) return 'Адресът е твърде дълъг (до 200 знака).';
    if (t.contains('name_mismatch')) return 'Името не съвпада – храмът не е изтрит.';
    if (t.contains('member_pending')) return 'Човекът още чака одобрение за влизане в храма.';
    if (t.contains('not_assignee')) return 'Само свещеникът, за когото е събитието, може да отговори.';
    if (t.contains('survey_empty')) return 'Оценете поне един раздел или напишете нещо.';
    if (t.contains('survey_too_soon')) return 'Току-що изпратихте анкетата. Опитайте пак след малко.';
    if (t.contains('stmt_month_open')) return 'Извлечение се въвежда само за завършил месец.';
    if (t.contains('stmt_no_opening')) return 'Първо въведете началното салдо по банката.';
    if (t.contains('stmt_before_opening')) return 'Месецът е преди началното салдо по банката.';
    if (t.contains('stmt_exists')) return 'За този месец вече има извлечение. Ако е грешно – сторнирайте го.';
    if (t.contains('stmt_pending')) return 'Има чакащи записи по банката до края на месеца – първо ги решете.';
    if (t.contains('stmt_in_low')) {
      return 'Постъпленията по извлечението са по-малко от вече записаните внасяния и банкови приходи – проверете ги.';
    }
    if (t.contains('stmt_out_low')) {
      return 'Плащанията по извлечението са по-малко от вече записаните тегления и банкови разходи – проверете ги.';
    }
    if (t.contains('stmt_end_mismatch')) {
      return 'Наличността не съвпада с извлечението – проверете внасянията и тегленията за месеца.';
    }
    if (t.contains('stmt_entries_pending')) return 'Записите от извлечението още чакат одобрение – първо ги решете.';
    if (t.contains('stmt_entry')) return 'Този запис е от банково извлечение – сторнира се цялото извлечение от „Банка“.';
    if (t.contains('month_not_over')) return 'Приключва се само изминал месец.';
    if (t.contains('pending_in_month')) return 'В този месец има чакащи записи – първо ги решете.';
    if (t.contains('already_closed')) return 'Месецът вече е приключен или чака одобрение.';
    if (t.contains('future_date')) return 'Датата не може да е в бъдещето.';
    if (t.contains('opening_exists')) return 'Началното салдо вече е въведено. Ако е грешно, сторнирайте го.';
    if (t.contains('not_cash_holder')) return 'Само касиерът и председателят могат да направят това.';
    if (t.contains('own_entry')) return 'Свой запис не може да одобрите – одобрява го другият.';
    if (t.contains('not_cashier')) return 'Приходите от свещениците ги приема касиерът.';
    if (t.contains('no_bank')) return 'Банковата сметка не е включена в настройките на касата.';
    if (t.contains('bad_amount')) return 'Въведете сума, по-голяма от нула.';
    if (t.contains('already_reversed')) return 'Записът вече е сторниран.';
    if (t.contains('not_reversible')) return 'Този запис не може да се сторнира.';
    if (t.contains('reason_required')) return 'Напишете причина за сторното.';
    if (t.contains('not_church_event')) return 'Това събитие не изисква потвърждение.';
    if (t.contains('has_duties')) {
      return 'Има предстоящи дежурства. Първо ги дайте на друг свещеник, после го направете канцелария.';
    }
    if (t.contains('has_events')) {
      return 'Има предстоящи служби на негово име. Първо ги възложете на свещеник, после го направете канцелария.';
    }
    if (t.contains('office_not_assignee')) return 'Канцеларията записва служби, но не ги извършва – изберете свещеник.';
    if (t.contains('office_no_duty')) return 'Канцеларията не дежури.';
    if (t.contains('office_no_leave')) return 'Канцеларията не заявява почивки.';
    if (t.contains('office_no_cash')) return 'Канцеларията няма достъп до касата.';
    if (t.contains('office_not_chair')) return 'Канцеларията не може да е председател.';
    if (t.contains('not_for_chair')) return 'Председателят не може да е канцелария.';
    if (t.contains('not_today')) return 'Поправя се само запис, въведен днес. За по-стар – „Сторнирай“.';
    if (t.contains('not_last')) {
      return 'Изтрива се само последният запис в книгата, за да останат номерата поред. Използвайте „Поправи“ или „Сторнирай“.';
    }
    if (t.contains('approved_by_other')) return 'Записът е одобрен от другия – вече само със сторно.';
    if (t.contains('month_closed')) return 'Месецът е приключен – записът се поправя само със сторно.';
    if (t.contains('not_owner')) return 'Поправя само който е въвел записа.';
    if (t.contains('bad_name')) return 'Напишете име на вида (до 60 знака).';
    if (t.contains('too_many')) return 'Има твърде много свои видове. Махнете някой ненужен.';
    if (t.contains('not_enough_stock')) {
      final what = t.contains('cert_baptism_dup')
          ? 'дубликати на кръщелни свидетелства'
          : t.contains('cert_baptism')
          ? 'кръщелни свидетелства'
          : t.contains('cert_wedding')
              ? 'венчални свидетелства'
              : t.contains('diploma')
                  ? 'грамоти'
                  : 'наличност';
      return 'В склада няма достатъчно $what. Заредете склада и опитайте пак.';
    }
    if (t.contains('event_has_income')) {
      return 'Приходът от събитието е записан в касата. Първо го сторнирайте, после върнете събитието.';
    }
    if (t.contains('one_cashier')) {
      return 'В храма вече има касиер. Първо махнете правото на сегашния касиер.';
    }
    if (t.contains('not_manager')) return 'Само председателят може да направи това.';
    if (t.contains('cannot_remove_self')) return 'Не можете да премахнете себе си.';
    if (t.contains('same_password') || t.contains('should be different')) {
      return 'Новата парола трябва да е различна от старата.';
    }
    if (t.contains('weak_password') || t.contains('at least')) return 'Паролата е твърде кратка – поне 6 знака.';
    if (t.contains('approvals_locked')) return 'Второто одобрение е задължително (решение на създателя).';
    if (t.contains('amount_check')) return 'Сумата е твърде голяма – най-много 12 цифри.';
    if (t.contains('duty_overlap')) return 'В тези дни вече има дежурен. Изберете други дати.';
    if (t.contains('duty_too_long')) return 'Едно дежурство е най-много 2 месеца.';
    if (t.contains('swap_exists')) return 'За това дежурство вече има молба за размяна.';
    if (t.contains('duty_past')) return 'Минало дежурство не се разменя.';
    if (t.contains('leave_over')) return 'Тази почивка вече е приключила.';
    if (t.contains('last_manager')) return 'Храмът трябва да има поне един председател.';
    if (t.contains('row-level security') || t.contains('permission')) {
      return 'Нямате права за това.';
    }
    if (t.contains('socket') || t.contains('network') || t.contains('failed host lookup') ||
        t.contains('timed out') || t.contains('connection')) {
      return 'Няма връзка с интернет. Опитайте отново.';
    }
    return 'Нещо се обърка: $text';
  }

  /// Казва на сървъра коя версия ползва този профил (вижда се само в
  /// прегледа на създателя). Най-много веднъж на 30 минути.
  DateTime? _versionAt;
  Future<void> _reportVersion() async {
    if (currentUser == null) return;
    final now = DateTime.now();
    if (_versionAt != null && now.difference(_versionAt!).inMinutes < 30) return;
    _versionAt = now;
    try {
      await _db.rpc('report_version', params: {'p_build': buildNumber});
    } catch (e) {
      debugPrint('Версията не се записа: $e');
    }
  }

  // ------------------------------------------------------------------
  // Чат
  // ------------------------------------------------------------------
  /// Чатът се вижда, ако създателят го е включил (създателят го вижда винаги).
  bool get chatOn => chatEnabledGlobal || isCreator;

  /// Съобщенията в разговор: 'c' = общият чат, иначе id на колегата.
  List<ChatMessage> chatThread(String churchId, String thread) {
    final me = currentUser?.id;
    return _chat.where((m) {
      if (m.churchId != churchId) return false;
      if (thread == 'c') return m.recipientId == null;
      return (m.senderId == thread && m.recipientId == me) || (m.senderId == me && m.recipientId == thread);
    }).toList()
      // Най-старото горе, най-новото долу (както във Viber).
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  int chatUnread(String churchId, String thread) {
    final me = currentUser?.id;
    final read = _chatReads['$churchId|$thread'];
    return chatThread(churchId, thread)
        .where((m) => m.senderId != me && (read == null || m.createdAt.isAfter(read)))
        .length;
  }

  /// Всички непрочетени в храма (общ чат + лични).
  int chatUnreadTotal(String churchId) {
    final me = currentUser?.id;
    final threads = <String>{'c'};
    for (final m in _chat.where((m) => m.churchId == churchId && m.recipientId != null)) {
      threads.add(m.senderId == me ? m.recipientId! : m.senderId);
    }
    return threads.fold(0, (a, t) => a + chatUnread(churchId, t));
  }

  /// Непрочетени във всички мои храмове – за балончето на „Чат“.
  int chatUnreadAll() => myChurches.fold(0, (a, c) => a + chatUnreadTotal(c.id));

  /// Другите храмове (не избрания) с непрочетени: (храм, брой).
  List<(Church, int)> chatUnreadOther() => [
        for (final c in myChurches)
          if (c.id != currentChurchId)
            if (chatUnreadTotal(c.id) case final n when n > 0) (c, n),
      ];

  bool chatMuted(String churchId, String thread) =>
      _chatMutes.any((m) => m.$1 == currentUser?.id && m.$2 == churchId && m.$3 == thread);

  /// Кой е заглушил общия чат (вижда председателят).
  List<String> chatMutedBy(String churchId) =>
      _chatMutes.where((m) => m.$2 == churchId && m.$3 == 'c').map((m) => m.$1).toList();

  Future<void> sendChat(String churchId, String? recipient, String body) async {
    try {
      final r = await _db.rpc('chat_send', params: {'p_church': churchId, 'p_recipient': recipient, 'p_body': body});
      final m = ChatMessage.fromRow(Map<String, dynamic>.from(r as Map));
      _chat.add(m);
      _chatReads['$churchId|${recipient ?? 'c'}'] = DateTime.now();
      notifyListeners();
      unawaited(_invokeNotify({'type': 'chat', 'message_id': m.id}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> deleteChat(ChatMessage m) async {
    try {
      await _db.rpc('chat_delete', params: {'p_id': m.id});
      _chat.removeWhere((x) => x.id == m.id);
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> markChatRead(String churchId, String thread) async {
    if (chatUnread(churchId, thread) == 0) return;
    _chatReads['$churchId|$thread'] = DateTime.now();
    notifyListeners();
    try {
      await _db.rpc('chat_read', params: {'p_church': churchId, 'p_thread': thread});
    } catch (_) {}
  }

  Future<void> muteChat(String churchId, String thread, bool mute) async {
    try {
      await _db.rpc('chat_mute', params: {'p_church': churchId, 'p_thread': thread, 'p_mute': mute});
      final me = currentUser!.id;
      _chatMutes.removeWhere((m) => m.$1 == me && m.$2 == churchId && m.$3 == thread);
      if (mute) _chatMutes.add((me, churchId, thread));
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  // `me` се подава изрично: при отваряне на приложението currentUser още не е
  // зареден и иначе моите „прочетено“ се губеха → старите съобщения светеха като нови.
  void _setChatReads(List<Map<String, dynamic>> rows, [String? me]) {
    me ??= currentUser?.id;
    _chatReads.clear();
    _chatSeen.clear();
    for (final r in rows) {
      final at = DateTime.parse(r['read_at'] as String).toLocal();
      if (r['user_id'] == me) {
        _chatReads['${r['church_id']}|${r['thread']}'] = at;
      } else {
        _chatSeen['${r['user_id']}|${r['church_id']}|${r['thread']}'] = at;
      }
    }
  }

  /// Кой е видял съобщението (без изпратилия). В общия чат – колегите,
  /// в личен разговор – другият човек.
  List<String> chatSeenBy(ChatMessage m) {
    final out = <String>[];
    _chatSeen.forEach((k, at) {
      final parts = k.split('|');
      if (parts.length != 3 || parts[1] != m.churchId || parts[0] == m.senderId) return;
      final matches = m.recipientId == null
          ? parts[2] == 'c'
          : parts[0] == m.recipientId && parts[2] == m.senderId;
      if (matches && !at.isBefore(m.createdAt)) out.add(parts[0]);
    });
    return out;
  }

  DateTime? chatSeenAt(String userId, ChatMessage m) =>
      _chatSeen['$userId|${m.churchId}|${m.recipientId == null ? 'c' : m.senderId}'];

  /// Леко опресняване само на чата (докато разговорът е отворен).
  Future<void> pollChat(String churchId) async {
    try {
      final rows = await _db.from('chat_messages').select().eq('church_id', churchId).order('created_at', ascending: true);
      final reads = await _db.from('chat_reads').select();
      _chat
        ..removeWhere((m) => m.churchId == churchId)
        ..addAll(rows.map(ChatMessage.fromRow));
      _setChatReads(reads);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> creatorSetChat(bool on) async {
    try {
      await _db.rpc('creator_set_chat', params: {'p_on': on});
      chatEnabledGlobal = on;
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  // ------------------------------------------------------------------
  // Съобщения, обратна връзка и инструменти на създателя
  // ------------------------------------------------------------------
  /// Съобщения от създателя, които още не съм потвърдил с „ОК“.
  List<Announcement> announcementsToAck(String churchId) => _announcements
      .where((a) =>
          !_announcementsSeen.contains(a.id) &&
          (a.recipientId != null || a.churchId == null || a.churchId == churchId))
      .toList();

  Future<void> ackAnnouncement(Announcement a) async {
    _announcementsSeen.add(a.id);
    notifyListeners();
    try {
      await _db.rpc('announcement_ack', params: {'p_id': a.id});
    } catch (_) {}
  }

  /// Отговор на лично писмо от Кайрос – отива в „Отзиви“ при създателя.
  Future<void> replyToAnnouncement(Announcement a, String body) async {
    try {
      await _db.from('feedback').insert({
        'body': body.trim(),
        'build': buildNumber,
        'church_id': currentChurchId,
        'announcement_id': a.id,
      });
      unawaited(_invokeNotify({'type': 'creator_event', 'kind': 'feedback'}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
    await ackAnnouncement(a);
  }

  Future<void> sendFeedback(String body, {Uint8List? photo}) async {
    final me = currentUser;
    if (me == null) return;
    try {
      String? path;
      if (photo != null) {
        path = '${me.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
        await _db.storage.from('feedback').uploadBinary(path, photo,
            fileOptions: const FileOptions(contentType: 'image/jpeg'));
      }
      await _db.from('feedback').insert({
        'body': body.trim(),
        'build': buildNumber,
        'church_id': currentChurchId,
        'photo_path': path,
      });
      unawaited(_invokeNotify({'type': 'creator_event', 'kind': 'feedback'}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<Uint8List?> feedbackPhoto(String path) async {
    try {
      return await _db.storage.from('feedback').download(path);
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ анкета

  /// Да се отвори ли анкетата сама (30 дни след регистрацията, не преди 7.01.2027, веднъж).
  Future<bool> surveyDue() async {
    try {
      return await _db.rpc('survey_due') == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> surveyMarkShown() async {
    try {
      await _db.rpc('survey_mark_shown');
    } catch (_) {}
  }

  Future<void> submitSurvey({
    required bool anonymous,
    required Map<String, Map<String, Object>> ratings,
    String? missing,
    int? recommend,
    String? frequency,
    String? source,
    String? sourceOther,
    String? device,
  }) async {
    final platform = kIsWeb
        ? 'web'
        : defaultTargetPlatform == TargetPlatform.iOS
            ? 'ios'
            : 'android';
    try {
      await _db.rpc('survey_submit', params: {
        'p_anonymous': anonymous,
        'p_ratings': ratings,
        'p_missing': missing,
        'p_recommend': recommend,
        'p_frequency': frequency,
        'p_platform': platform,
        'p_build': buildNumber,
        'p_source': source,
        'p_source_other': sourceOther,
        'p_device': device,
      });
      // Известие до създателя – само за отговор с име (анонимният не издава кой е по часа).
      if (!anonymous) unawaited(_invokeNotify({'type': 'creator_event', 'kind': 'survey'}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<List<Map<String, dynamic>>> creatorSurvey() async {
    final r = await _db.rpc('creator_survey');
    return [for (final x in (r as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
  }

  Future<Map<String, dynamic>> creatorExtra() async {
    final r = await _db.rpc('creator_extra');
    return Map<String, dynamic>.from(r as Map);
  }

  Future<void> creatorAnnounce(String title, String body, String? churchId) async {
    try {
      final r = await _db.rpc('creator_announce', params: {'p_title': title, 'p_body': body, 'p_church': churchId});
      unawaited(_invokeNotify({'type': 'announcement', 'announcement_id': (r as Map)['id']}));
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Лично писмо от Кайрос до един човек.
  Future<void> creatorMessage(String userId, String title, String body) async {
    try {
      final r = await _db.rpc('creator_message', params: {'p_user': userId, 'p_title': title, 'p_body': body});
      unawaited(_invokeNotify({'type': 'announcement', 'announcement_id': (r as Map)['id']}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> creatorSetMinBuild(int build) async {
    try {
      await _db.rpc('creator_set_min_build', params: {'p_build': build});
      minBuild = build;
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> creatorChurchSettings(String churchId, {bool? cash, bool? stock, bool? approvalsOff}) async {
    try {
      await _db.rpc('creator_church_settings',
          params: {'p_church': churchId, 'p_cash': cash, 'p_stock': stock, 'p_approvals_off': approvalsOff});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<List<Map<String, dynamic>>> creatorChurchMembers(String churchId) async {
    final r = await _db.rpc('creator_church_members', params: {'p_church': churchId});
    return (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> creatorSetChair(String churchId, String userId) async {
    try {
      await _db.rpc('creator_set_chair', params: {'p_church': churchId, 'p_user': userId});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Храмовете на човек с ролите му (само създателят).
  Future<List<Map<String, dynamic>>> creatorUserChurches(String userId) async {
    try {
      final r = await _db.rpc('creator_user_churches', params: {'p_user': userId});
      return ((r as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Създателят сменя ролята в храм; човекът и председателят получават карта и известие.
  Future<void> creatorSetRole(String churchId, String userId, {required bool chair, required bool cashier}) async {
    try {
      final r = await _db.rpc('creator_set_role',
          params: {'p_church': churchId, 'p_user': userId, 'p_chair': chair, 'p_cashier': cashier});
      _notifyAnnouncements(r);
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Създателят търси човек по име, потребителско име или телефон.
  Future<List<Map<String, dynamic>>> creatorPeopleSearch(String q) async {
    final r = await _creatorRpc<dynamic>('creator_people_search', {'p_q': q});
    return (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Създателят добавя свещеник в храм (в празен храм – като председател).
  Future<void> creatorAddMember(String churchId, String userId) async {
    try {
      final r = await _db.rpc('creator_add_member', params: {'p_church': churchId, 'p_user': userId});
      _notifyAnnouncements(r);
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Създателят изважда човек от храм.
  Future<void> creatorRemoveMember(String churchId, String userId) async {
    try {
      final r = await _db.rpc('creator_remove_member', params: {'p_church': churchId, 'p_user': userId});
      _notifyAnnouncements(r);
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<T> _creatorRpc<T>(String fn, [Map<String, dynamic>? params]) async {
    try {
      return await _db.rpc(fn, params: params) as T;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// „Какво вижда“ – картината на приложението през очите на човек.
  Future<Map<String, dynamic>> creatorViewAs(String userId) async =>
      Map<String, dynamic>.from(await _creatorRpc<Map>('creator_view_as', {'p_user': userId}));

  /// Дневник на действията – за човек или за храм.
  Future<List<Map<String, dynamic>>> creatorActivity({String? userId, String? churchId}) async {
    final r = await _creatorRpc<List>('creator_activity', {'p_user': userId, 'p_church': churchId, 'p_limit': 200});
    return r.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  /// Кои профили са спрени: id → дата.
  Future<Map<String, dynamic>> creatorPeopleFlags() async =>
      Map<String, dynamic>.from(await _creatorRpc<Map>('creator_people_flags'));

  /// Пробно известие до един човек. Връща текст за резултата.
  Future<String> creatorTestPush(String userId) async {
    try {
      final res = await _db.functions.invoke('notify', body: {'type': 'creator_test', 'user_id': userId});
      final d = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      final sent = (d['sent'] as num?)?.toInt() ?? 0;
      final stale = (d['stale'] as num?)?.toInt() ?? 0;
      if (d['reason'] == 'only_self' || d['reason'] == 'no_recipients') {
        return 'Няма получатели – известието не е изпратено.';
      }
      if (d['reason'] == 'no_devices') {
        return 'Няма записан телефон – известия не могат да стигнат. Нека отвори приложението и разреши известията.';
      }
      if (sent > 0) {
        return 'Изпратено до $sent ${sent == 1 ? 'телефон' : 'телефона'}. Попитайте дали е излязло.'
            '${stale > 0 ? ' ($stale стар телефон е изчистен.)' : ''}';
      }
      if (stale > 0) return 'Записаният телефон е стар (приложението е преинсталирано). Нека отвори Кайрос отново.';
      return 'Известието не тръгна (грешка при Google). Опитайте след малко.';
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Напомняне за нова версия: до колко устройства ще стигне и кога е пратено последно.
  Future<({int devices, DateTime? lastAt})> creatorVersionReminderInfo() async {
    try {
      final res = await _db.functions.invoke('notify', body: {'type': 'version_reminder', 'dry_run': true});
      final d = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      final last = d['last_at'] as String?;
      return (devices: (d['devices'] as num?)?.toInt() ?? 0, lastAt: last == null ? null : DateTime.parse(last).toLocal());
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Праща напомнянето до всички. Връща текст за резултата.
  Future<String> creatorSendVersionReminder(String title, String body) async {
    try {
      final res = await _db.functions
          .invoke('notify', body: {'type': 'version_reminder', 'title': title, 'body': body});
      final d = res.data is Map ? Map<String, dynamic>.from(res.data as Map) : <String, dynamic>{};
      final sent = (d['sent'] as num?)?.toInt() ?? 0;
      if (sent > 0) return 'Изпратено до $sent ${sent == 1 ? 'устройство' : 'устройства'}.';
      if (d['reason'] == 'no_devices') return 'Няма записани устройства – известието не е изпратено.';
      return 'Известието не тръгна (грешка при Google). Опитайте след малко.';
    } on FunctionException catch (e) {
      if (e.status == 429) return 'Вече е изпратено през последните 24 часа.';
      throw AppError(_friendly(e));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Примерният храм: създава профилите (с [password] – първия път) и
  /// пълни данни около днешната дата. Връща потребителските имена.
  Future<List<String>> creatorDemo({String? password}) async {
    try {
      final r = await _db.functions.invoke('demo', body: {if (password != null && password.isNotEmpty) 'password': password});
      await refresh();
      return ((r.data as Map)['usernames'] as List).cast<String>();
    } on FunctionException catch (e) {
      final err = '${(e.details is Map) ? (e.details as Map)['error'] : ''}';
      throw AppError(switch (err) {
        'password_needed' => 'Първия път задайте парола за примерните профили.',
        'weak_password' => 'Паролата трябва да е поне 8 знака.',
        'forbidden' => 'Само създателят може.',
        _ => 'Не стана. Опитайте пак.',
      });
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Временно спиране / пускане на профил.
  Future<void> creatorSuspend(String userId, bool on) async {
    try {
      await _db.functions.invoke('suspend_user', body: {'user_id': userId, 'suspend': on});
    } on FunctionException catch (e) {
      throw AppError(e.status == 403 ? 'Само създателят може да спира профили.' : 'Не стана. Опитайте пак.');
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Създателят сменя имейла на човек (без писмо за потвърждение).
  Future<void> creatorChangeEmail(String userId, String email) async {
    try {
      await _db.functions.invoke('change_email', body: {'user_id': userId, 'email': email.trim()});
    } on FunctionException catch (e) {
      final d = '${e.details}';
      if (d.contains('bad_email')) throw AppError('Имейлът не изглежда правилен.');
      if (d.contains('email_taken')) throw AppError('Този имейл вече е на друг профил.');
      if (e.status == 403) throw AppError('Само създателят може да сменя имейли.');
      throw AppError('Не стана. Опитайте пак.');
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Каса на храм за създателя: чакащи записи и приключени месеци.
  Future<Map<String, dynamic>> creatorCashOverview(String churchId) async =>
      Map<String, dynamic>.from(await _creatorRpc<Map>('creator_cash_overview', {'p_church': churchId}));

  Future<void> creatorCashDecide(String entryId, bool approve, String? reason) async {
    final r = await _creatorRpc<dynamic>(
        'creator_cash_decide', {'p_entry': entryId, 'p_approve': approve, 'p_reason': reason});
    _notifyAnnouncements(r);
    await refresh();
  }

  Future<void> creatorCashReopen(String churchId, String month) async {
    final r = await _creatorRpc<dynamic>('creator_cash_reopen', {'p_church': churchId, 'p_month': month});
    _notifyAnnouncements(r);
    await refresh();
  }

  /// Какво има в храма (преди изтриване).
  Future<Map<String, dynamic>> creatorChurchSummary(String churchId) async =>
      Map<String, dynamic>.from(await _creatorRpc<Map>('creator_church_summary', {'p_church': churchId}));

  /// Създателят изтрива храм; членовете получават съобщение.
  Future<void> creatorDeleteChurch(String churchId, String name) async {
    final r = await _creatorRpc<dynamic>('creator_delete_church', {'p_church': churchId, 'p_name': name});
    _notifyAnnouncements(r);
    await refresh();
  }

  void _notifyAnnouncements(dynamic ids) {
    for (final id in ((ids as List?) ?? const [])) {
      unawaited(_invokeNotify({'type': 'announcement', 'announcement_id': '$id'}));
    }
  }

  /// Изтрива отзиви и снимките им (само създателят).
  Future<void> creatorDeleteFeedback(List<(String id, String? photo)> items) async {
    if (items.isEmpty) return;
    try {
      final photos = items.map((x) => x.$2).whereType<String>().toList();
      if (photos.isNotEmpty) await _db.storage.from('feedback').remove(photos);
      await _db.rpc('creator_feedback_delete', params: {'p_ids': items.map((x) => x.$1).toList()});
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> creatorFeedbackDone(String id, bool done) async {
    try {
      await _db.rpc('creator_feedback_done', params: {'p_id': id, 'p_done': done});
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> creatorDeleteUser(String userId) async {
    try {
      final r = await _db.functions.invoke('delete_user', body: {'user_id': userId});
      final d = r.data;
      if (d is! Map || d['ok'] != true) throw AppError('Профилът не можа да се изтрие.');
    } on AppError {
      rethrow;
    } catch (e) {
      final t = e.toString();
      if (t.contains('is_chair')) {
        throw AppError('Той е председател на храм с други свещеници. Първо определете нов председател.');
      }
      throw AppError(_friendly(e));
    }
  }

  /// Приел ли е текущия текст за личните данни.
  bool get needsPrivacy => currentUser != null && currentUser!.privacyVersion < kPrivacyVersion;

  Future<void> acceptPrivacy() async {
    try {
      await _db.rpc('privacy_accept', params: {'p_version': kPrivacyVersion});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Влязъл е с временна парола от председателя – трябва да си избере своя.
  bool mustChangePassword = false;

  Future<void> _checkPassword() async {
    try {
      final v = await _db.rpc('password_must_change') == true;
      if (v != mustChangePassword) {
        mustChangePassword = v;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> changePassword(String newPassword) async {
    try {
      await _db.auth.updateUser(UserAttributes(password: newPassword));
      await _db.rpc('password_changed');
      mustChangePassword = false;
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Председателят дава временна парола на свещеник от храма си.
  Future<String> resetPassword(String churchId, String userId) async {
    try {
      final r = await _db.functions.invoke('reset_password', body: {'church_id': churchId, 'user_id': userId});
      final d = r.data;
      if (d is Map && d['password'] is String) return d['password'] as String;
      throw AppError('Паролата не можа да се смени.');
    } on AppError {
      rethrow;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> _checkCreator() async {
    try {
      isCreator = await _db.rpc('is_creator') == true;
    } catch (_) {
      isCreator = false;
    }
  }

  // ------------------------------------------------ известия в браузъра
  /// not-configured | ios-install | unsupported | denied | granted | default
  String webPush = kIsWeb ? webPushStatus() : 'unsupported';
  bool _webPushHooked = false;

  /// Сайтът: ако известията вече са разрешени – записва браузъра; с [ask] –
  /// пита човека (само от бутона „Включи известията“).
  Future<bool> registerWebPush({bool ask = false}) async {
    if (!kIsWeb || currentUser == null) return false;
    if (!_webPushHooked) {
      _webPushHooked = true;
      onWebPush(() => unawaited(refresh()));
    }
    final t = await webPushToken(ask: ask);
    webPush = webPushStatus();
    notifyListeners();
    if (t == null) return false;
    if (t == _pushToken) return true;
    try {
      await _db.rpc('register_device', params: {'p_token': t, 'p_platform': 'web'});
      _pushToken = t;
      return true;
    } catch (e) {
      debugPrint('Браузърът не се записа: $e');
      return false;
    }
  }

  /// Записва това устройство на сървъра, за да идват push известия.
  Future<void> _registerPush() async {
    if (kIsWeb) {
      await registerWebPush();
      return;
    }
    if (!Push.ready || currentUser == null || currentUser!.suspended) return;
    Push.onEvent ??= () => unawaited(refresh());
    final token = await Push.token();
    if (token == null) return;
    if (token != _pushToken) {
      try {
        await _db.rpc('register_device', params: {'p_token': token});
        _pushToken = token;
      } catch (e) {
        debugPrint('Устройството не се записа: $e');
      }
    }
    _tokenSub ??= Push.tokenRefresh.listen((t) async {
      if (currentUser == null) return;
      try {
        await _db.rpc('register_device', params: {'p_token': t});
        _pushToken = t;
      } catch (_) {}
    });
  }

  // ------------------------------------------------------------------
  // Вход и регистрация
  // ------------------------------------------------------------------
  bool get isLoggedIn => currentUser != null;

  /// Връща текст на грешка или null при успех.
  Future<String?> register({
    required String fullName,
    required String username,
    required String email,
    required String password,
    String? dioceseId,
  }) async {
    final uname = username.trim().toLowerCase();
    if (dioceseId == null) return 'Изберете епархия.';
    if (!RegExp(r'^[a-z0-9._-]{3,30}$').hasMatch(uname)) {
      return 'Потребителското име трябва да е от 3 до 30 латински букви, цифри, точка или тире.';
    }
    if (fullName.trim().length < 2) return 'Въведете име.';
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim())) {
      return 'Въведете правилен имейл. Той е нужен при забравена парола.';
    }
    if (password.length < 6) return 'Паролата трябва да е поне 6 знака.';
    try {
      final free = await _db.rpc('username_available', params: {'p_username': uname});
      if (free != true) return 'Това потребителско име вече е заето.';
      final res = await _db.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'username': uname, 'full_name': fullName.trim(), 'diocese_id': dioceseId},
      );
      if (res.session == null) {
        return 'Профилът е създаден. Отворете писмото, което изпратихме на ${email.trim()}, '
            'потвърдете имейла и после влезте.';
      }
      // Съгласието е дадено с отметката при регистрацията.
      try {
        await _db.rpc('privacy_accept', params: {'p_version': kPrivacyVersion});
      } catch (_) {}
      unawaited(_invokeNotify({'type': 'creator_event', 'kind': 'new_user'}));
      unawaited(_sendSignupSource());
      currentChurchId = null;
      await _prefs.remove(_kChurch);
      loading = true;
      notifyListeners();
      await refresh();
      return null;
    } on AuthException catch (e) {
      final t = e.message.toLowerCase();
      if (t.contains('already registered') || t.contains('already been registered')) {
        return 'С този имейл вече има профил. Влезте с него.';
      }
      if (t.contains('database error')) return 'Това потребителско име вече е заето.';
      if (t.contains('password')) return 'Паролата е твърде слаба. Изберете по-дълга.';
      if (t.contains('rate limit')) return 'Твърде много опити. Изчакайте няколко минути.';
      return _friendly(e);
    } catch (e) {
      return _friendly(e);
    }
  }

  /// Вход с потребителско име (или имейл) и парола.
  Future<String?> login(String usernameOrEmail, String password,
      {bool remember = true}) async {
    final id = usernameOrEmail.trim();
    rememberMe = remember;
    await _prefs.setBool(_kRemember, remember);
    if (remember) {
      lastUsername = id;
      await _prefs.setString(_kLastUser, id);
    } else {
      lastUsername = '';
      await _prefs.remove(_kLastUser);
    }
    if (id.isEmpty || password.isEmpty) return 'Въведете потребителско име и парола.';
    try {
      if (id.contains('@')) {
        await _db.auth.signInWithPassword(email: id, password: password);
      } else {
        final res = await _db.functions.invoke('login',
            body: {'username': id.toLowerCase(), 'password': password});
        final data = res.data;
        final refreshToken = data is Map ? data['refresh_token'] as String? : null;
        if (refreshToken == null) return 'Грешно потребителско име или парола.';
        await _db.auth.setSession(refreshToken);
      }
      loading = true;
      notifyListeners();
      await refresh();
      if (currentUser == null) return syncError ?? 'Профилът не можа да се зареди.';
      return null;
    } on FunctionException catch (e) {
      final d = e.details.toString();
      if (d.contains('email_not_confirmed')) {
        return 'Имейлът още не е потвърден. Отворете писмото от Кайрос.';
      }
      if (d.contains('suspended')) return kSuspendedText;
      if (d.contains('too_many_attempts') || e.status == 429) {
        return 'Твърде много грешни опита. Изчакайте 15 минути или натиснете „Забравена парола?“.';
      }
      if (e.status == 401 || e.status == 400) return 'Грешно потребителско име или парола.';
      return _friendly(e);
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('banned')) return kSuspendedText;
      if (e.message.toLowerCase().contains('invalid')) {
        return 'Грешен имейл или парола.';
      }
      return _friendly(e);
    } catch (e) {
      return _friendly(e);
    }
  }

  /// Изпраща писмо за нова парола.
  Future<String?> sendPasswordReset(String email) async {
    try {
      await _db.auth.resetPasswordForEmail(email.trim());
      return null;
    } catch (e) {
      return _friendly(e);
    }
  }

  /// Събитията, които аз ще извърша (във всички мои храмове) – за тях идват
  /// напомняния, дори ако ги е записал колега.
  Iterable<ChurchEvent> get _myEvents {
    final u = currentUser;
    if (u == null) return const [];
    final ids = myChurches.map((c) => c.id).toSet();
    return _events.where((e) =>
        e.assigneeId == u.id &&
        ids.contains(e.churchId) &&
        e.status == EventStatus.planned &&
        e.isAccepted);
  }

  Future<void> rescheduleReminders() {
    unawaited(HomeWidgets.publish(this));
    return _rescheduleNotifications();
  }

  Future<void> _rescheduleNotifications() => Notifier.rescheduleAll(_myEvents, duties: _myDuties,
      tasks: myTasks.where((n) => !n.assigneeOf(currentUser?.id)!.done && n.deadline != null),
      cashClose: _cashCloseReminders());

  // ------------------------------------------------- ПИН за касата и склада
  static const _kPinPhone = 'cash_pin_phone';

  /// Има ли зададен ПИН (зарежда се с данните).
  bool cashPinSet = false;

  /// Кога е отключено и последното движение в касата/склада.
  DateTime? _pinActivity;

  /// На телефона ПИН-ът е по желание (на компютъра/в сайта – винаги, ако е зададен).
  bool get cashPinOnPhone => _prefs.getBool(_kPinPhone) ?? false;

  Future<void> setCashPinOnPhone(bool v) async {
    await _prefs.setBool(_kPinPhone, v);
    notifyListeners();
  }

  bool get cashPinRequired => cashPinSet && (kIsWeb || cashPinOnPhone);

  /// Отключено ли е (5 минути без движение – заключва се).
  bool get cashUnlocked =>
      !cashPinRequired ||
      (_pinActivity != null && DateTime.now().difference(_pinActivity!) < const Duration(minutes: 5));

  void cashTouch() {
    if (_pinActivity != null) _pinActivity = DateTime.now();
  }

  /// Заключва (при излизане от касата/склада – без преначертаване).
  void cashLock() => _pinActivity = null;

  /// Заключва и преначертава (смяна на раздела на компютъра).
  void cashLeave() {
    if (_pinActivity == null) return;
    _pinActivity = null;
    notifyListeners();
  }

  Future<void> _loadPinStatus() async {
    try {
      final r = await _db.rpc('cash_pin_status');
      final set = r is Map && r['set'] == true;
      if (set != cashPinSet) {
        cashPinSet = set;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Отключване с ПИН. false – грешен ПИН.
  Future<bool> unlockCash(String pin) async {
    try {
      final ok = await _db.rpc('cash_pin_check', params: {'p_pin': pin}) == true;
      if (ok) {
        _pinActivity = DateTime.now();
        notifyListeners();
      }
      return ok;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Нов ПИН (първи път – без стария) или смяна със стария.
  Future<void> setCashPin(String? oldPin, String newPin) async {
    try {
      await _db.rpc('cash_pin_set', params: {'p_old': oldPin, 'p_new': newPin});
      cashPinSet = true;
      _pinActivity = DateTime.now();
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Забравен ПИН: вход с паролата и нов ПИН.
  Future<void> resetCashPin(String password, String newPin) async {
    final u = currentUser;
    if (u == null) throw AppError('Влезте отново.');
    final err = await login(u.username, password, remember: rememberMe);
    if (err != null) throw AppError(err);
    try {
      await _db.rpc('cash_pin_reset', params: {'p_new': newPin});
      cashPinSet = true;
      _pinActivity = DateTime.now();
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  // ------------------------------------------------- „Приключете касата“
  static const _kCashRemind = 'cash_close_remind';

  /// Напомняне до председателя и касиера в края на месеца (включено по
  /// подразбиране; изключва се от профила).
  bool get cashCloseRemind => _prefs.getBool(_kCashRemind) ?? true;

  Future<void> setCashCloseRemind(bool v) async {
    await _prefs.setBool(_kCashRemind, v);
    notifyListeners();
    await _rescheduleNotifications();
  }

  /// Има ли храм, в който виждам касата (за ключа в профила).
  bool get holdsAnyCash => myChurches.any((c) => c.cashEnabled && canSeeCash(c.id));

  List<(String, String, DateTime, String)> _cashCloseReminders() {
    if (!cashCloseRemind) return const [];
    final now = DateTime.now();
    final fmt = DateFormat('LLLL', 'bg');
    final out = <(String, String, DateTime, String)>[];
    for (final c in myChurches) {
      if (!c.cashEnabled || !canSeeCash(c.id)) continue;
      for (var k = 0; k < 2; k++) {
        final m = DateTime(now.year, now.month + k, 1);
        final last = DateTime(m.year, m.month + 1, 0, 18);
        if (!last.isAfter(now) || isMonthClosed(c.id, m)) continue;
        out.add((c.id, c.name, last, fmt.format(m)));
        break;
      }
    }
    return out;
  }

  Iterable<Duty> get _myDuties {
    final u = currentUser;
    if (u == null) return const [];
    final ids = myChurches.map((c) => c.id).toSet();
    return _duties.where((d) => d.userId == u.id && ids.contains(d.churchId));
  }

  // ------------------------------------------------------------------
  // График на дежурствата
  // ------------------------------------------------------------------
  List<Duty> dutiesOf(String churchId) => _duties.where((d) => d.churchId == churchId).toList()
    ..sort((a, b) => a.start.compareTo(b.start));

  Duty? dutyOn(String churchId, DateTime day) =>
      _duties.where((d) => d.churchId == churchId && d.covers(day)).firstOrNull;

  Duty? dutyById(String id) => _duties.where((d) => d.id == id).firstOrNull;

  /// Дежурният днес (или следващият, ако днес няма).
  Duty? currentDuty(String churchId) => dutyOn(churchId, DateTime.now());

  Duty? nextDuty(String churchId) {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return dutiesOf(churchId).where((d) => d.start.isAfter(today)).firstOrNull;
  }

  /// Одобрена почивка на свещеника, която се застъпва с периода.
  LeaveRequest? leaveConflict(String churchId, String userId, DateTime a, DateTime b) => _leaves
      .where((l) =>
          l.churchId == churchId &&
          l.userId == userId &&
          l.status == LeaveStatus.approved &&
          !l.start.isAfter(b) &&
          !l.end.isBefore(a))
      .firstOrNull;

  List<DutySwap> swapsOf(String churchId) =>
      _swaps.where((w) => w.churchId == churchId).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// Молби за размяна към мен (чакат моя отговор).
  List<DutySwap> swapsForMe(String churchId) =>
      swapsOf(churchId).where((w) => w.status == 'peer' && w.toUser == currentUser?.id).toList();

  /// Размени, които чакат председателя.
  List<DutySwap> swapsForChair(String churchId) =>
      isManagerOf(churchId) ? swapsOf(churchId).where((w) => w.status == 'chair').toList() : [];

  DutySwap? openSwapFor(String dutyId) =>
      _swaps.where((w) => w.isOpen && (w.fromDuty == dutyId || w.toDuty == dutyId)).firstOrNull;

  Future<void> _dutyNotify(dynamic res) async {
    final by = <String, List<int>>{};
    for (final r in (res as List? ?? const [])) {
      final m = Map<String, dynamic>.from(r as Map);
      (by[m['user_id'] as String] ??= []).add((m['log_id'] as num).toInt());
    }
    for (final e in by.entries) {
      if (e.key == currentUser?.id) continue;
      unawaited(_invokeNotify({'type': 'duty', 'user_id': e.key, 'log_ids': e.value}));
    }
  }

  Future<void> addDuty(String churchId, String userId, DateTime start, DateTime end, String note) async {
    try {
      final res = await _db.rpc('duty_add', params: {
        'p_church': churchId,
        'p_user': userId,
        'p_start': _iso(start),
        'p_end': _iso(end),
        'p_note': note.trim().isEmpty ? null : note.trim(),
      });
      await refresh();
      unawaited(_dutyNotify(res));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> updateDuty(Duty d, String userId, DateTime start, DateTime end, String note) async {
    try {
      final res = await _db.rpc('duty_update', params: {
        'p_duty': d.id,
        'p_user': userId,
        'p_start': _iso(start),
        'p_end': _iso(end),
        'p_note': note.trim().isEmpty ? null : note.trim(),
      });
      await refresh();
      unawaited(_dutyNotify(res));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> deleteDuty(Duty d) async {
    try {
      final res = await _db.rpc('duty_delete', params: {'p_duty': d.id});
      await refresh();
      unawaited(_dutyNotify(res));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> addDutySeries(String churchId, DateTime start, int days, List<String> users, int count) async {
    try {
      final res = await _db.rpc('duty_series', params: {
        'p_church': churchId,
        'p_start': _iso(start),
        'p_days': days,
        'p_users': users,
        'p_count': count,
      });
      await refresh();
      unawaited(_dutyNotify(res));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> requestSwap(Duty mine, Duty other, String note) async {
    try {
      final r = await _db.rpc('duty_swap_request',
          params: {'p_from': mine.id, 'p_to': other.id, 'p_note': note.trim().isEmpty ? null : note.trim()});
      await refresh();
      unawaited(_invokeNotify({'type': 'duty_swap', 'swap_id': (r as Map)['id']}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> answerSwap(DutySwap w, bool accept) async {
    try {
      await _db.rpc('duty_swap_peer', params: {'p_swap': w.id, 'p_accept': accept});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    unawaited(_invokeNotify({'type': 'duty_swap', 'swap_id': w.id}));
  }

  Future<void> decideSwap(DutySwap w, bool approve, String reason) async {
    try {
      await _db.rpc('duty_swap_decide',
          params: {'p_swap': w.id, 'p_approve': approve, 'p_reason': reason.trim().isEmpty ? null : reason.trim()});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    unawaited(_invokeNotify({'type': 'duty_swap', 'swap_id': w.id}));
  }

  Future<void> cancelSwap(DutySwap w) async {
    try {
      await _db.rpc('duty_swap_cancel', params: {'p_swap': w.id});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    unawaited(_invokeNotify({'type': 'duty_swap', 'swap_id': w.id}));
  }

  Future<void> logout() async {
    await Notifier.cancelAll();
    // Спираме push известията за този профил на това устройство.
    final token = _pushToken;
    if (token != null) {
      try {
        await _db.rpc('unregister_device', params: {'p_token': token});
      } catch (_) {}
      _pushToken = null;
    }
    await Push.deleteToken();
    _clear();
    currentChurchId = null;
    _openPrimary = true;
    unawaited(_prefs.remove(_kPrimary));
    await _prefs.remove(_kChurch);
    notifyListeners();
    unawaited(HomeWidgets.publish(this));
    try {
      await _db.auth.signOut();
    } catch (_) {
      // Без интернет сесията се изтрива само на телефона – достатъчно е.
    }
  }

  // ------------------------------------------------------------------
  // Храмове
  // ------------------------------------------------------------------
  /// Храмовете, в които съм одобрен.
  List<Church> get myChurches {
    final u = currentUser;
    if (u == null) return [];
    final ids = _members
        .where((m) => m.userId == u.id && m.isActive)
        .map((m) => m.churchId)
        .toSet();
    final prim = u.primaryChurch;
    // Основният най-отгоре, после по азбучен ред.
    return _churches.where((c) => ids.contains(c.id)).toList()
      ..sort((a, b) {
        if (a.id == prim) return -1;
        if (b.id == prim) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
  }

  bool isPrimary(String churchId) => currentUser?.primaryChurch == churchId;

  // ---------------------------------------------------------------- епархии

  /// Моите длъжности в митрополията.
  List<StaffEntry> get myStaff => _staff.where((e) => e.userId == currentUser?.id).toList();
  List<StaffEntry> staffOf(String userId) => _staff.where((e) => e.userId == userId).toList();
  bool get isMetropolitan => myStaff.any((e) => e.role == StaffRole.metropolitan);
  bool isMetropolitanOf(String? dioceseId) =>
      myStaff.any((e) => e.role == StaffRole.metropolitan && e.dioceseId == dioceseId);

  /// Има ли изглед „Епархия“ (длъжностите над храмовете, без служителите).
  bool get hasDioceseView => myStaff.any((e) => e.role != StaffRole.employee);

  /// В администрацията ли съм (чатът „Митрополия“).
  bool get isAdmin => myStaff.any((e) => e.role.admin);
  String? get adminDioceseId => myStaff.where((e) => e.role.admin).firstOrNull?.dioceseId;
  bool get isEmployee => myStaff.any((e) => e.role == StaffRole.employee);

  /// Показва ли се митрополитският изглед вместо храма: митрополитът и
  /// администрацията по подразбиране (минават към храма с „Към храма“);
  /// наместниците – ако нямат храм.
  bool get showMetro =>
      (isAdmin && ((metroMode ?? startMetro ?? isMetropolitan) || currentChurch == null)) ||
      (myStaff.isNotEmpty && currentChurch == null);

  /// Пурпурната значка до името: „Секретар на митрополията“, „Наместник – …“, „Счетоводител“.
  String? staffBadge(String userId) {
    final es = staffOf(userId);
    if (es.isEmpty) return null;
    final e = es.reduce((a, b) => a.role.index <= b.role.index ? a : b);
    return switch (e.role) {
      StaffRole.metropolitan => 'Митрополит',
      StaffRole.secretary => 'Секретар на митрополията',
      StaffRole.protosyngel => 'Протосингел',
      StaffRole.vicar => 'Наместник · ${vicariateName(e.vicariateId) ?? ''}',
      StaffRole.employee => e.title ?? 'Служител в митрополията',
    };
  }

  // ------------------------------------------------- чат „Митрополия“

  List<MetroMessage> metroThread(String thread) {
    final me = currentUser?.id;
    final d = adminDioceseId;
    return _metroMsgs.where((m) {
      if (m.dioceseId != d) return false;
      if (thread == 'c') return m.recipientId == null;
      return (m.senderId == me && m.recipientId == thread) || (m.senderId == thread && m.recipientId == me);
    }).toList();
  }

  int metroUnread(String thread) {
    final me = currentUser?.id;
    final since = _metroReads[thread] ?? DateTime(2000);
    return metroThread(thread).where((m) => m.senderId != me && m.createdAt.isAfter(since)).length;
  }

  int get metroUnreadAll {
    if (!isAdmin) return 0;
    final threads = {'c', ...metroPeople.map((x) => '${x['user_id']}')};
    return threads.fold(0, (a, t) => a + metroUnread(t));
  }

  Future<void> loadMetroPeople() async {
    final d = adminDioceseId;
    if (d == null) return;
    try {
      final r = await _db.rpc('metro_admin_people', params: {'p_diocese': d});
      metroPeople = (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> metroSend(String thread, String body) async {
    final d = adminDioceseId;
    if (d == null || body.trim().isEmpty) return;
    try {
      final row = await _db.rpc('metro_chat_send',
          params: {'p_diocese': d, 'p_recipient': thread == 'c' ? null : thread, 'p_body': body.trim()});
      final m = MetroMessage.fromRow(Map<String, dynamic>.from(row as Map));
      _metroMsgs.add(m);
      _metroReads[thread] = DateTime.now();
      notifyListeners();
      unawaited(_invokeNotify({'type': 'metro_chat', 'message_id': m.id}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> metroRead(String thread) async {
    final d = adminDioceseId;
    if (d == null) return;
    _metroReads[thread] = DateTime.now();
    notifyListeners();
    try {
      await _db.rpc('metro_chat_read', params: {'p_diocese': d, 'p_thread': thread});
    } catch (_) {}
  }

  Future<void> metroDelete(String id) async {
    try {
      await _db.rpc('metro_chat_delete', params: {'p_id': id});
      _metroMsgs.removeWhere((m) => m.id == id);
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  // ------------------------------------------------- кабинетът на владиката

  bool get isSecretary => myStaff.any((e) => e.role == StaffRole.secretary);

  /// Епархията, чийто календар водя (митрополит или секретар).
  String? get cabinetDioceseId => myStaff
      .where((e) => e.role == StaffRole.metropolitan || e.role == StaffRole.secretary)
      .firstOrNull
      ?.dioceseId;

  /// Повиквания към мен, на които още не съм отговорил (до 30 минути).
  List<MetroCall> get openCallsForMe {
    final me = currentUser?.id;
    final since = DateTime.now().subtract(const Duration(minutes: 30));
    return _calls.where((c) => c.calleeId == me && c.answer == null && c.createdAt.isAfter(since)).toList();
  }

  /// Моите повиквания (на владиката) от последните 12 часа – най-новите отгоре.
  List<MetroCall> get myCallsMade {
    final me = currentUser?.id;
    final since = DateTime.now().subtract(const Duration(hours: 12));
    return _calls.where((c) => c.callerId == me && c.createdAt.isAfter(since)).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<int> metroCall(List<String> users, String? note) async {
    try {
      final r = await _db.rpc('metro_call', params: {'p_users': users, 'p_note': note});
      final ids = (r as List).map((e) => '$e').toList();
      await refresh();
      unawaited(_invokeNotify({'type': 'metro_call', 'call_ids': ids}));
      return ids.length;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> metroCallAnswer(String id, bool coming) async {
    try {
      await _db.rpc('metro_call_answer', params: {'p_id': id, 'p_answer': coming ? 'coming' : 'cannot'});
      await refresh();
      unawaited(_invokeNotify({'type': 'metro_call_answer', 'call_id': id}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  // ------------------------------------------------------------ оперативка

  /// Бележките от оперативката (само митрополитът ги вижда всички).
  List<MetroNote> get metroNotes => List.unmodifiable(_metroNotes);

  /// Страницата за деня: бележките от този ден; за днес – и недовършените
  /// от предишните дни (минават напред).
  List<MetroNote> notesForDay(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    final today = DateTime.now();
    final isToday = d == DateTime(today.year, today.month, today.day);
    return _metroNotes.where((n) => n.day == d || (isToday && n.day.isBefore(d) && !n.complete)).toList()
      ..sort((a, b) {
        final c = (a.complete ? 1 : 0).compareTo(b.complete ? 1 : 0);
        return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
      });
  }

  /// Задачи, възложени на мен от митрополита – неизпълнените първи.
  List<MetroNote> get myTasks {
    final me = currentUser?.id;
    return _metroNotes.where((n) => n.assigneeOf(me) != null).toList()
      ..sort((a, b) {
        final ad = a.assigneeOf(me)!.done, bd = b.assigneeOf(me)!.done;
        if (ad != bd) return ad ? 1 : -1;
        final x = a.deadline ?? DateTime(9999), y = b.deadline ?? DateTime(9999);
        return x.compareTo(y);
      });
  }

  int get myOpenTasks => myTasks.where((n) => !n.assigneeOf(currentUser?.id)!.done).length;

  Future<void> metroNoteSave({
    String? id,
    required DateTime day,
    required String body,
    DateTime? deadline,
    bool hasTime = false,
    List<String> users = const [],
  }) async {
    try {
      final r = await _db.rpc('metro_note_save', params: {
        'p_id': id,
        'p_day': DateFormat('yyyy-MM-dd').format(day),
        'p_body': body,
        'p_deadline': deadline?.toUtc().toIso8601String(),
        'p_has_time': hasTime,
        'p_users': users,
      });
      await refresh();
      if (users.isNotEmpty) unawaited(_invokeNotify({'type': 'metro_task', 'note_id': '$r'}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> metroNoteDone(String id, bool done) async {
    try {
      await _db.rpc('metro_note_done', params: {'p_id': id, 'p_done': done});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> metroNoteDelete(String id) async {
    try {
      await _db.rpc('metro_note_delete', params: {'p_id': id});
      _metroNotes.removeWhere((n) => n.id == id);
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Изпълнителят: „Изпълнено“ (с бележка по желание) или отмяна.
  Future<void> metroTaskDone(String noteId, bool done, {String? comment}) async {
    try {
      await _db.rpc('metro_task_done', params: {'p_note': noteId, 'p_done': done, 'p_comment': comment});
      await refresh();
      if (done) unawaited(_invokeNotify({'type': 'metro_task_done', 'note_id': noteId}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Митрополитът връща задачата на изпълнителя.
  Future<void> metroTaskReturn(String noteId, String userId, {String? reason}) async {
    try {
      await _db.rpc('metro_task_return', params: {'p_note': noteId, 'p_user': userId, 'p_reason': reason});
      await refresh();
      unawaited(_invokeNotify({'type': 'metro_task_returned', 'note_id': noteId, 'user_id': userId}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Календарът на владиката (каквото сървърът ми позволява да видя).
  List<MetroEvent> get metroEvents => [..._metroEvents]..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  Future<void> metroEventSave({
    String? id,
    required DateTime startsAt,
    DateTime? endsAt,
    bool allDay = false,
    required String title,
    String? place,
    String? note,
    bool private = false,
  }) async {
    final d = cabinetDioceseId;
    if (d == null) return;
    try {
      await _db.rpc('metro_event_save', params: {
        'p_id': id,
        'p_diocese': d,
        'p_starts': startsAt.toUtc().toIso8601String(),
        'p_ends': endsAt?.toUtc().toIso8601String(),
        'p_all_day': allDay,
        'p_title': title,
        'p_place': place,
        'p_note': note,
        'p_private': private,
      });
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> metroEventDelete(String id) async {
    try {
      await _db.rpc('metro_event_delete', params: {'p_id': id});
      _metroEvents.removeWhere((e) => e.id == id);
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Храм, гледан от митрополията: адрес, Булстат и дежурствата.
  Future<Map<String, dynamic>> dioceseChurch(String churchId) async {
    try {
      final r = await _db.rpc('diocese_church', params: {'p_church': churchId});
      return Map<String, dynamic>.from(r as Map);
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  void setMetroMode(bool on) {
    metroMode = on;
    notifyListeners();
  }

  /// Изгледът „Епархия“ (сървърът решава какво се вижда).
  Future<Map<String, dynamic>> dioceseOverview([String? dioceseId]) async {
    try {
      final r = await _db.rpc('diocese_overview', params: {'p_diocese': dioceseId});
      return Map<String, dynamic>.from(r as Map);
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> staffSet(String userId, StaffRole role, {String? vicariateId, String? title}) async {
    try {
      await _db.rpc('staff_set',
          params: {'p_user': userId, 'p_role': role.code, 'p_vicariate': vicariateId, 'p_title': title});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Човек в администрацията по потребителско име (секретар, протосингел,
  /// служител) – митрополитът или създателят.
  Future<void> staffAddByUsername(String dioceseId, String username, StaffRole role, {String? title}) async {
    try {
      await _db.rpc('staff_add', params: {
        'p_diocese': dioceseId,
        'p_username': username.trim(),
        'p_role': role.code,
        'p_title': title?.trim(),
      });
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  // ------------------------------------------------ календар в Google / iPhone

  /// Личната връзка за абонамент: {token, scope, with_names}.
  Future<Map<String, dynamic>> calendarFeed() async {
    try {
      return Map<String, dynamic>.from(await _db.rpc('calendar_feed_get') as Map);
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> calendarFeedSet(String scope, bool withNames) async {
    try {
      await _db.rpc('calendar_feed_set', params: {'p_scope': scope, 'p_with_names': withNames});
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<Map<String, dynamic>> calendarFeedReset() async {
    try {
      return Map<String, dynamic>.from(await _db.rpc('calendar_feed_reset') as Map);
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Създателят: епархията на човек.
  Future<String?> creatorUserDiocese(String userId) async {
    try {
      final r = await _db.rpc('creator_user_diocese', params: {'p_user': userId});
      return r as String?;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Хора от епархията за администрацията – търсене по име или телефон.
  Future<List<Map<String, dynamic>>> staffCandidates(String dioceseId, String q) async {
    try {
      final r = await _db.rpc('staff_candidates', params: {'p_diocese': dioceseId, 'p_q': q});
      return (r as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> staffRemove(String userId, StaffRole role, {String? vicariateId}) async {
    try {
      await _db.rpc('staff_remove', params: {'p_user': userId, 'p_role': role.code, 'p_vicariate': vicariateId});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Епархиите и околиите (публични – трябват още при регистрация).
  Future<void> loadPlaces() async {
    try {
      final r = await Future.wait([
        _db.from('dioceses').select().order('sort'),
        _db.from('vicariates').select().order('sort'),
      ]);
      _dioceses
        ..clear()
        ..addAll(r[0].map(Diocese.fromRow));
      _vicariates
        ..clear()
        ..addAll(r[1].map(Vicariate.fromRow));
      notifyListeners();
    } catch (_) {}
  }

  /// Епархиите за избор (без скритата „Тест“, освен за създателя).
  List<Diocese> get dioceses => _dioceses.where((d) => !d.hidden || isCreator).toList();

  List<Vicariate> vicariatesOf(String? dioceseId) =>
      _vicariates.where((v) => v.dioceseId == dioceseId).toList()
        ..sort((a, b) => a.isCenter != b.isCenter ? (a.isCenter ? -1 : 1) : a.sort.compareTo(b.sort));

  String? dioceseName(String? id) => _dioceses.where((d) => d.id == id).firstOrNull?.name;
  String? vicariateName(String? id) => _vicariates.where((v) => v.id == id).firstOrNull?.name;

  /// „Старозагорска епархия · Казанлъшка духовна околия“.
  String churchPlace(Church c) =>
      [dioceseName(c.dioceseId), vicariateName(c.vicariateId)].whereType<String>().join(' · ');

  /// Околията на храма – сменя я само създателят.
  Future<void> setChurchVicariate(String churchId, String vicariateId) async {
    try {
      await _db.rpc('church_set_vicariate', params: {'p_church': churchId, 'p_vicariate': vicariateId});
      final v = _vicariates.where((x) => x.id == vicariateId).firstOrNull;
      final c = _churches.where((x) => x.id == churchId).firstOrNull;
      if (c != null && v != null) {
        c.vicariateId = v.id;
        c.dioceseId = v.dioceseId;
      }
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Създателят сменя епархията на човек; връща колко храма е напуснал.
  Future<int> creatorSetUserDiocese(String userId, String dioceseId) async {
    try {
      final n = await _db.rpc('creator_set_user_diocese', params: {'p_user': userId, 'p_diocese': dioceseId});
      await refresh();
      return (n as num?)?.toInt() ?? 0;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Създателят добавя (id == null) или преименува околия.
  Future<void> creatorSaveVicariate(String dioceseId, String? id, String name) async {
    try {
      await _db.rpc('creator_vicariate_save', params: {'p_diocese': dioceseId, 'p_id': id, 'p_name': name});
      await loadPlaces();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Отбелязва (или маха с null) основния храм.
  Future<void> setPrimaryChurch(String? churchId) async {
    try {
      await _db.rpc('set_primary_church', params: {'p_church': churchId});
      currentUser?.primaryChurch = churchId;
      if (churchId == null) {
        await _prefs.remove(_kPrimary);
      } else {
        await _prefs.setString(_kPrimary, churchId);
      }
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Колко неща чакат мен в този храм (картите в Начало без „малко в склада“).
  int waitingIn(String churchId) {
    final ch = _churches.where((c) => c.id == churchId).firstOrNull;
    final cashOn = ch?.cashEnabled ?? true;
    final stockOn = ch?.stockEnabled ?? true;
    var n = announcementsToAck(churchId).length +
        leavesToAck(churchId).length +
        chairOffers.where((c) => c.id == churchId).length +
        archieraticToConfirm.where((e) => e.churchId == churchId).length +
        awaitingMyConfirmation.where((e) => e.churchId == churchId).length +
        declinedForReview(churchId).length +
        swapsForMe(churchId).length +
        swapsForChair(churchId).length +
        pendingLeaves(churchId).length;
    if (cashOn) {
      n += cashReturnsToAck(churchId).length + closesToApprove(churchId).length + cashToDecide(churchId).length;
    }
    if (stockOn) n += stockToDecide(churchId).length;
    if (isManagerOf(churchId)) n += pendingRequests(churchId).length;
    return n;
  }

  /// Има ли нещо чакащо в друг мой храм (за точката при „смени“).
  bool get waitingElsewhere =>
      myChurches.any((c) => c.id != currentChurchId && waitingIn(c.id) > 0);

  /// Храмовете, в които чакам одобрение от председателя.
  List<Church> get pendingChurches {
    final u = currentUser;
    if (u == null) return [];
    final ids = _members
        .where((m) => m.userId == u.id && m.isPending)
        .map((m) => m.churchId)
        .toSet();
    return _churches.where((c) => ids.contains(c.id)).toList();
  }

  /// Свещениците, които чакат одобрение в храма (вижда ги председателят).
  List<(AppUser, Membership)> pendingRequests(String churchId) => [
        for (final m in _members.where((m) => m.churchId == churchId && m.isPending))
          (
            _profiles.where((p) => p.id == m.userId).firstOrNull ??
                AppUser(id: m.userId, username: '', fullName: 'Нов свещеник'),
            m
          ),
      ];

  /// Одобрява чакащ свещеник и му праща известие.
  Future<void> approveMember(String churchId, String userId) async {
    try {
      await _db.rpc('approve_member', params: {'p_church': churchId, 'p_user': userId});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    unawaited(_invokeNotify({'type': 'member_approved', 'church_id': churchId, 'user_id': userId}));
  }

  /// Отказва чакащ свещеник (премахва заявката).
  Future<void> declineMember(String churchId, String userId) => removeMember(churchId, userId);

  Future<void> _invokeNotify(Map<String, dynamic> body) async {
    try {
      await _db.functions.invoke('notify', body: body);
    } catch (e) {
      debugPrint('Известието не тръгна: $e');
    }
  }

  // Личните профили на колегите (виждат се в общ храм) и снимките им.
  final Map<String, ProfileDetails> _details = {};
  final Map<String, String> _detailsStamp = {};
  final Map<String, Uint8List> _photos = {};
  final Map<String, String> _photoStamp = {};
  final Set<String> _photoLoading = {};
  String? _myPhotoStamp;

  ProfileDetails? detailsOf(String userId) =>
      userId == currentUser?.id ? myDetails : _details[userId];

  /// Снимката на свещеник (или null). Сваля се при първо поискване и при смяна.
  Uint8List? photoOf(String? userId) {
    if (userId == null) return null;
    if (userId == currentUser?.id) return myPhoto;
    final path = _details[userId]?.photoPath;
    if (path == null) return null;
    final stamp = '$path@${_detailsStamp[userId]}';
    if (_photoStamp[userId] != stamp && !_photoLoading.contains(userId)) {
      _photoLoading.add(userId);
      unawaited(_downloadPhoto(userId, path, stamp));
    }
    return _photos[userId];
  }

  Future<void> _downloadPhoto(String userId, String path, String stamp) async {
    try {
      _photos[userId] = await _db.storage.from('avatars').download(path);
    } catch (e) {
      _photos.remove(userId);
      debugPrint('Снимката не се свали: $e');
    }
    _photoStamp[userId] = stamp;
    _photoLoading.remove(userId);
    notifyListeners();
  }

  Future<void> _loadDetails() async {
    unawaited(_loadPinStatus());
    try {
      final rows = await _db.from('profile_details').select();
      _details.clear();
      _detailsStamp.clear();
      for (final r in rows) {
        final id = r['user_id'] as String;
        _details[id] = ProfileDetails.fromRow(r);
        _detailsStamp[id] = r['updated_at']?.toString() ?? '';
      }
      final me = currentUser?.id;
      myDetails = (me == null ? null : _details[me]) ?? ProfileDetails();
      final path = myDetails.photoPath;
      final stamp = path == null ? null : '$path@${_detailsStamp[me]}';
      if (stamp != _myPhotoStamp) {
        myPhoto = path == null ? null : await _db.storage.from('avatars').download(path);
        _myPhotoStamp = stamp;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Личните профили не се заредиха: $e');
    }
  }

  /// Записва личния профил (три имена, дати, имен ден).
  Future<void> saveDetails(ProfileDetails d) async {
    try {
      final row = await _db
          .from('profile_details')
          .upsert({...d.toRow(), 'user_id': currentUser!.id})
          .select()
          .single();
      myDetails = ProfileDetails.fromRow(row);
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Качва нова снимка (JPEG) в частното хранилище и я записва в профила.
  Future<void> uploadPhoto(Uint8List bytes) async {
    final path = '${currentUser!.id}/avatar.jpg';
    try {
      await _db.storage.from('avatars').uploadBinary(path, bytes,
          fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'));
      final d = myDetails.copy()..photoPath = path;
      await saveDetails(d);
      myPhoto = bytes;
      _myPhotoStamp = null;
      unawaited(_loadDetails());
      notifyListeners();
    } on AppError {
      rethrow;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Премахва снимката.
  Future<void> removePhoto() async {
    final path = myDetails.photoPath;
    try {
      if (path != null) await _db.storage.from('avatars').remove([path]);
      final d = myDetails.copy()..photoPath = null;
      await saveDetails(d);
      myPhoto = null;
      notifyListeners();
    } on AppError {
      rethrow;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Има ли свещеникът право [perm] в храма. Председателят има всички.
  bool hasPermission(String churchId, String perm, {String? userId}) {
    final uid = userId ?? currentUser?.id;
    final m = _members
        .where((m) => m.churchId == churchId && m.userId == uid && m.isActive)
        .firstOrNull;
    if (m == null) return false;
    return m.isManager || m.permissions.contains(perm);
  }

  /// Касиер: достъп до касата (председателят винаги има).
  bool canSeeCash(String churchId) => hasPermission(churchId, 'cash');

  // ------------------------------------------------------------------
  // Каса
  // ------------------------------------------------------------------
  CashSettings cashSettings(String churchId) => _cashSettings[churchId] ?? const CashSettings();

  /// Назначеният касиер (не председателят) или null.
  String? cashierOf(String churchId) => _members
      .where((m) =>
          m.churchId == churchId && m.isActive && !m.isManager && m.permissions.contains('cash'))
      .firstOrNull
      ?.userId;

  bool _isHolder(String churchId, String userId) => hasPermission(churchId, 'cash', userId: userId);

  /// Записите, които виждам (целия храм за касиер/председател, иначе своите).
  List<CashEntry> cashEntries(String churchId) => _cash.where((e) => e.churchId == churchId).toList()
    ..sort((a, b) {
      final d = b.date.compareTo(a.date);
      return d != 0 ? d : b.createdAt.compareTo(a.createdAt);
    });

  List<CashEntry> myCashEntries(String churchId) =>
      cashEntries(churchId).where((e) => e.createdBy == currentUser?.id).toList();

  // ------------------------------------------------------------------
  // Склад (води се като касата: председател и касиер)
  // ------------------------------------------------------------------
  List<StockMove> stockMoves(String churchId, {StockItem? item}) => _stock
      .where((m) => m.churchId == churchId && (item == null || m.item == item))
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Map<StockItem, int> stockOf(String churchId) => stockBalances(_stock.where((m) => m.churchId == churchId));

  int stockMin(String churchId, StockItem i) => _stockMin['$churchId|${i.code}'] ?? i.defaultMin;

  /// Текуща покупна цена (без ДДС) – null, ако не е въведена.
  double? stockPrice(String churchId, StockItem i) => _stockPrice['$churchId|${i.code}'];

  Future<void> setStockPrice(String churchId, StockItem item, double? price) async {
    try {
      await _db.rpc('stock_set_price', params: {'p_church': churchId, 'p_item': item.code, 'p_price': price});
      final k = '$churchId|${item.code}';
      if (price == null) {
        _stockPrice.remove(k);
      } else {
        _stockPrice[k] = price;
      }
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Изключен ли е артикулът от склада на храма (храмът не го държи).
  /// Дубликатите са изключени, докато храмът сам не ги включи или зареди.
  bool stockHidden(String churchId, StockItem i) {
    final k = '$churchId|${i.code}';
    if (_stockHidden.contains(k)) return true;
    if (i == StockItem.certBaptismDup) {
      return !_stockShown.contains(k) && !_stock.any((m) => m.churchId == churchId && m.item == i);
    }
    return _stockHidden.contains(k);
  }

  /// Артикулите, които храмът държи (без изключените).
  List<StockItem> stockItems(String churchId) =>
      StockItem.values.where((i) => !stockHidden(churchId, i)).toList();

  Future<void> setStockHidden(String churchId, StockItem item, bool hidden) async {
    try {
      await _db.rpc('stock_set_hidden', params: {'p_church': churchId, 'p_item': item.code, 'p_hidden': hidden});
      final k = '$churchId|${item.code}';
      hidden ? _stockHidden.add(k) : _stockHidden.remove(k);
      hidden ? _stockShown.remove(k) : _stockShown.add(k);
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Видовете под границата (за предупреждението на началния екран).
  List<StockItem> lowStock(String churchId) {
    if (!canSeeCash(churchId)) return [];
    final b = stockOf(churchId);
    return stockItems(churchId).where((i) => b[i]! <= stockMin(churchId, i)).toList();
  }

  List<StockMove> stockToDecide(String churchId) {
    final me = currentUser?.id;
    if (!canSeeCash(churchId)) return [];
    return _stock.where((m) => m.churchId == churchId && m.isPending && m.createdBy != me).toList();
  }

  Future<void> loadStock(String churchId, StockItem item, int qty, String note, {double? price}) async {
    try {
      final row = await _db.rpc('stock_load', params: {
        'p_church': churchId,
        'p_item': item.code,
        'p_qty': qty,
        'p_note': note,
        'p_price': price,
      });
      if (price != null) _stockPrice['$churchId|${item.code}'] = price;
      final mv = StockMove.fromRow(Map<String, dynamic>.from(row as Map));
      _stock.add(mv);
      notifyListeners();
      unawaited(_invokeNotify({'type': 'stock_loaded', 'move_id': mv.id}));
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<StockMove> writeOffStock(String churchId, StockItem item, int qty, String reason) async {
    try {
      final row = await _db.rpc('stock_writeoff',
          params: {'p_church': churchId, 'p_item': item.code, 'p_qty': qty, 'p_note': reason});
      final mv = StockMove.fromRow(Map<String, dynamic>.from(row as Map));
      _stock.add(mv);
      notifyListeners();
      if (mv.isPending) unawaited(_invokeNotify({'type': 'stock_pending', 'move_id': mv.id}));
      return mv;
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> decideStock(StockMove mv, bool approve, {String reason = ''}) async {
    try {
      await _db.rpc('stock_decide', params: {'p_move': mv.id, 'p_approve': approve, 'p_reason': reason});
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
    unawaited(_invokeNotify({'type': 'stock_decided', 'move_id': mv.id}));
  }

  /// Ревизиите, групирани по проверка (най-новите отгоре).
  List<List<StockAudit>> stockAudits(String churchId) {
    final by = <String, List<StockAudit>>{};
    for (final a in _audits.where((a) => a.churchId == churchId)) {
      (by[a.batch] ??= []).add(a);
    }
    final list = by.values.toList()
      ..sort((a, b) => b.first.createdAt.compareTo(a.first.createdAt));
    for (final l in list) {
      l.sort((a, b) => a.item.index.compareTo(b.item.index));
    }
    return list;
  }

  static String _newUuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Председателят изтрива ревизия (само архив – складът не се променя).
  Future<void> deleteAudit(String churchId, String batch) async {
    try {
      await _db.rpc('stock_audit_delete', params: {'p_church': churchId, 'p_batch': batch});
      _audits.removeWhere((a) => a.churchId == churchId && a.batch == batch);
      notifyListeners();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Записва ревизия (само проверка – наличността не се променя).
  Future<void> saveAudit(String churchId, Map<StockItem, int> counted, String note) async {
    final batch = _newUuid();
    try {
      for (final e in counted.entries) {
        await _db.rpc('stock_audit', params: {
          'p_church': churchId,
          'p_batch': batch,
          'p_item': e.key.code,
          'p_counted': e.value,
          'p_note': note,
        });
      }
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> setStockMin(String churchId, StockItem item, int min) async {
    try {
      await _db.rpc('stock_set_threshold', params: {'p_church': churchId, 'p_item': item.code, 'p_min': min});
      _stockMin['$churchId|${item.code}'] = min;
      notifyListeners();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  // ---- приключване на месеци
  CashPeriod? periodOf(String churchId, DateTime d) => _periods
      .where((p) => p.churchId == churchId && p.month.year == d.year && p.month.month == d.month)
      .firstOrNull;

  bool isMonthClosed(String churchId, DateTime d) => periodOf(churchId, d)?.isClosed ?? false;

  /// Месец, чакащ моето одобрение (председателят).
  List<CashPeriod> closesToApprove(String churchId) => isManagerOf(churchId)
      ? _periods
          .where((p) => p.churchId == churchId && !p.isClosed && p.requestedBy != currentUser?.id)
          .toList()
      : [];

  /// Мога ли да поискам приключване (касиерът; без касиер – председателят).
  bool canRequestClose(String churchId) {
    if (cashSettings(churchId).approvalsOff && canSeeCash(churchId)) return true;
    final cashier = cashierOf(churchId);
    return cashier == null ? isManagerOf(churchId) : cashier == currentUser?.id;
  }

  String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> requestClose(String churchId, DateTime month) async {
    final m = DateTime(month.year, month.month, 1);
    try {
      final row = await _db.rpc('cash_close_request', params: {'p_church': churchId, 'p_month': _iso(m)});
      await refresh();
      final st = (row as Map)['status'];
      if (st == 'pending') {
        unawaited(_invokeNotify({'type': 'cash_close_pending', 'church_id': churchId, 'month': _iso(m)}));
      }
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> decideClose(String churchId, DateTime month, bool approve) async {
    final m = DateTime(month.year, month.month, 1);
    try {
      await _db.rpc('cash_close_decide', params: {'p_church': churchId, 'p_month': _iso(m), 'p_approve': approve});
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
    unawaited(_invokeNotify(
        {'type': 'cash_close_decided', 'church_id': churchId, 'month': _iso(m), 'approved': approve}));
  }

  /// Въведеното начално салдо за сметката (чакащо или влязло) или null.
  CashEntry? openingFor(String churchId, String account) => _cash
      .where((e) =>
          e.churchId == churchId &&
          e.book == CashBook.opening &&
          e.account == account &&
          !e.isReturned &&
          !e.isReversal &&
          e.reversedBy == null)
      .firstOrNull;

  /// За кои сметки още може да се въведе начално салдо (еднократно).
  List<String> openingAccountsLeft(String churchId) => [
        if (openingFor(churchId, 'cash') == null) 'cash',
        if (cashSettings(churchId).hasBank && openingFor(churchId, 'bank') == null) 'bank',
      ];

  /// Мога ли да реша чакащия запис (същото правило като на сървъра).
  bool canDecideCash(CashEntry e) {
    final me = currentUser?.id;
    if (me == null || !e.isPending || e.createdBy == me || !canSeeCash(e.churchId)) return false;
    if (e.book == CashBook.income && !e.isReversal && !_isHolder(e.churchId, e.createdBy)) {
      final cashier = cashierOf(e.churchId);
      return cashier == null || cashier == me;
    }
    return true;
  }

  List<CashEntry> cashToDecide(String churchId) =>
      cashEntries(churchId).where(canDecideCash).toList().reversed.toList();

  Future<CashEntry> addCash({
    required CashBook book,
    required double amount,
    required String category,
    String categoryOther = '',
    String note = '',
    String account = 'cash',
    String? direction,
    String? eventId,
    DateTime? date,
    String donor = '',
    String handedBy = '',
  }) async {
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    try {
      final row = await _db.rpc('cash_add', params: {
        'p_church': currentChurchId,
        'p_book': book.name,
        'p_amount': amount,
        'p_category': category,
        'p_category_other': categoryOther,
        'p_note': note,
        'p_account': account,
        'p_direction': direction,
        'p_event': eventId,
        'p_date': date == null ? null : iso(date),
      });
      var e = CashEntry.fromRow(Map<String, dynamic>.from(row as Map));
      if (donor.trim().isNotEmpty && book == CashBook.income && category == 'Дарение') {
        await _db.rpc('cash_set_donor', params: {'p_entry': e.id, 'p_donor': donor.trim()});
        e = CashEntry.fromRow({...Map<String, dynamic>.from(row), 'donor': donor.trim()});
      }
      if (handedBy.trim().isNotEmpty && book == CashBook.income && canSeeCash(e.churchId)) {
        await _db.rpc('cash_set_handed', params: {'p_entry': e.id, 'p_name': handedBy.trim()});
        e = await _cashRow(e.id) ?? e;
      }
      _cash.add(e);
      notifyListeners();
      if (e.isPending) unawaited(_invokeNotify({'type': 'cash_pending', 'entry_id': e.id}));
      return e;
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> decideCash(CashEntry e, bool approve, {String reason = ''}) async {
    try {
      await _db.rpc('cash_decide', params: {'p_entry': e.id, 'p_approve': approve, 'p_reason': reason});
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
    unawaited(_invokeNotify({'type': 'cash_decided', 'entry_id': e.id}));
  }

  Future<CashEntry> reverseCash(CashEntry e, String reason) async {
    try {
      final row = await _db.rpc('cash_reverse', params: {'p_entry': e.id, 'p_reason': reason});
      final r = CashEntry.fromRow(Map<String, dynamic>.from(row as Map));
      await refresh();
      if (r.isPending) unawaited(_invokeNotify({'type': 'cash_pending', 'entry_id': r.id}));
      return r;
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Само за снимките на екраните (tool/shots): примерен храм без сървър.
  @visibleForTesting
  /// Само за снимките: храм, хора, събития, дежурства и почивки без сървър.
  void debugSeedCalendar({
    required String meId,
    required List<Map<String, dynamic>> profiles,
    required List<Map<String, dynamic>> churches,
    required List<Map<String, dynamic>> members,
    List<Map<String, dynamic>> events = const [],
    List<Map<String, dynamic>> duties = const [],
    List<Map<String, dynamic>> leaves = const [],
  }) {
    _profiles..clear()..addAll(profiles.map(AppUser.fromRow));
    _churches..clear()..addAll(churches.map(Church.fromRow));
    _members..clear()..addAll(members.map(Membership.fromRow));
    _events..clear()..addAll(events.map(ChurchEvent.fromRow));
    _duties..clear()..addAll(duties.map(Duty.fromRow));
    _leaves..clear()..addAll(leaves.map(LeaveRequest.fromRow));
    currentUser = _profiles.firstWhere((u) => u.id == meId);
    currentChurchId = _churches.first.id;
    lastSyncAt = DateTime.now();
  }

  void debugSeedCash(String churchId, List<CashCategory> cats, [List<CashHander> handers = const []]) {
    currentChurchId = churchId;
    _handers
      ..clear()
      ..addAll(handers);
    _cashCats
      ..clear()
      ..addAll(cats);
  }

  /// Своите видове приход/разход на храма.
  List<CashCategory> cashCategories(String churchId, CashBook book) =>
      _cashCats.where((c) => c.churchId == churchId && c.book == book).toList();

  /// Видовете за падащото меню: готовите, после своите, „Друго“ – най-накрая.
  List<String> cashCategoryNames(String churchId, CashBook book) {
    final base = book == CashBook.expense ? expenseCategories : incomeCategories;
    final own = cashCategories(churchId, book).map((c) => c.name).where((n) => !base.contains(n));
    return [...base.where((c) => c != 'Друго'), ...own, 'Друго'];
  }

  Future<String> addCashCategory(String churchId, CashBook book, String name) async {
    try {
      final r = await _db.rpc('cash_category_add',
          params: {'p_church': churchId, 'p_book': book == CashBook.expense ? 'expense' : 'income', 'p_name': name});
      final c = CashCategory.fromRow(Map<String, dynamic>.from(r as Map));
      _cashCats.removeWhere((x) => x.id == c.id);
      _cashCats.add(c);
      notifyListeners();
      return c.name;
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> deleteCashCategory(CashCategory c) async {
    try {
      await _db.rpc('cash_category_delete', params: {'p_id': c.id});
      _cashCats.removeWhere((x) => x.id == c.id);
      notifyListeners();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Поправките и изтриванията в касата (най-новите първи).
  List<CashChange> cashChanges(String churchId, {String? entryId}) => _cashChanges
      .where((c) => c.churchId == churchId && (entryId == null || c.entryId == entryId))
      .toList()
    ..sort((a, b) => b.at.compareTo(a.at));

  /// Може ли записът да се поправи или изтрие (сървърът проверява същото).
  bool canCorrectCash(CashEntry e) {
    final now = DateTime.now();
    final c = e.createdAt;
    return e.createdBy == currentUser?.id &&
        canSeeCash(e.churchId) &&
        c.year == now.year &&
        c.month == now.month &&
        c.day == now.day &&
        (e.book == CashBook.income || e.book == CashBook.expense) &&
        !e.isReversal &&
        e.reversedBy == null &&
        !_cash.any((x) => x.reverses == e.id) &&
        !isStatementEntry(e.id) &&
        !isMonthClosed(e.churchId, e.date) &&
        !e.isReturned &&
        (e.isPending || const ['holder', 'single', 'off'].contains(e.autoReason));
  }

  /// Изтрива се само последният номер в книгата (или запис, който още чака).
  bool canDeleteCash(CashEntry e) {
    if (!canCorrectCash(e)) return false;
    if (e.number == null) return true;
    final last = _cash
        .where((x) => x.churchId == e.churchId && x.book == e.book && x.number != null)
        .fold<int>(0, (m, x) => x.number! > m ? x.number! : m);
    return e.number == last;
  }

  Future<void> correctCash(CashEntry e,
      {required double amount, required String category, String categoryOther = '', String note = '', String reason = ''}) async {
    try {
      await _db.rpc('cash_correct', params: {
        'p_entry': e.id,
        'p_amount': amount,
        'p_category': category,
        'p_category_other': categoryOther,
        'p_note': note,
        'p_reason': reason,
      });
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<CashEntry?> _cashRow(String id) async {
    final r = await _db.from('cash_entries').select().eq('id', id).maybeSingle();
    return r == null ? null : CashEntry.fromRow(r);
  }

  /// Откъде е дошъл новият човек: от сайта (?src, ?r) или по покана с код.
  Future<void> _sendSignupSource() async {
    try {
      final saved = _prefs.getString(_kSignupSrc);
      final parts = (saved ?? '').split('|');
      var src = parts.first;
      final ref = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : null;
      if (src.isEmpty) src = (_prefs.getString('pending_join_code') ?? '').isNotEmpty ? 'invite' : '';
      if (src.isEmpty) return;
      await _db.rpc('set_signup_source', params: {'p_source': src, 'p_r': ref});
      await _prefs.remove(_kSignupSrc);
    } catch (_) {}
  }

  // ---------------------------------------------------------- броячи
  // Само общи бройки на ден (без връзка с човека): отваряния, екрани, глас.
  final Set<String> _countQueue = {};
  Timer? _countTimer;

  void count(String key) {
    if (_db.auth.currentUser == null) return;
    _countQueue.add(key);
    _countTimer ??= Timer(const Duration(seconds: 20), flushCounts);
  }

  Future<void> flushCounts() async {
    _countTimer?.cancel();
    _countTimer = null;
    if (_countQueue.isEmpty) return;
    final keys = _countQueue.toList();
    _countQueue.clear();
    try {
      await _db.rpc('bump_counters', params: {'p_keys': keys});
    } catch (_) {}
  }

  /// Кой е предал прихода – поправка от формата „Поправи“.
  Future<void> setCashHanded(CashEntry e, String name) async {
    try {
      await _db.rpc('cash_set_handed', params: {'p_entry': e.id, 'p_name': name});
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Запазените имена за „Предал“ (по азбучен ред).
  List<CashHander> cashHanders(String churchId) =>
      _handers.where((h) => h.churchId == churchId).toList()..sort((a, b) => a.name.compareTo(b.name));

  Future<String> addCashHander(String churchId, String name) async {
    try {
      final r = await _db.rpc('cash_hander_add', params: {'p_church': churchId, 'p_name': name});
      final h = CashHander.fromRow(Map<String, dynamic>.from(r as Map));
      _handers.removeWhere((x) => x.id == h.id);
      _handers.add(h);
      notifyListeners();
      return h.name;
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> deleteCashHander(CashHander h) async {
    try {
      await _db.rpc('cash_hander_delete', params: {'p_id': h.id});
      _handers.removeWhere((x) => x.id == h.id);
      notifyListeners();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> deleteCash(CashEntry e, String reason) async {
    try {
      await _db.rpc('cash_delete', params: {'p_entry': e.id, 'p_reason': reason});
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Банковите извлечения на храма (най-новият месец първи).
  List<CashBankStatement> bankStatements(String churchId) =>
      _bankStatements.where((x) => x.churchId == churchId).toList()..sort((a, b) => b.month.compareTo(a.month));

  /// Действащото извлечение за месеца (или null).
  CashBankStatement? bankStatementFor(String churchId, DateTime month) => _bankStatements
      .where((x) => x.churchId == churchId && x.isActive && x.month.year == month.year && x.month.month == month.month)
      .firstOrNull;

  /// Записът е част от действащо извлечение – сторнира се само с цялото извлечение.
  bool isStatementEntry(String entryId) =>
      _bankStatements.any((x) => x.isActive && (x.inEntry == entryId || x.outEntry == entryId));

  /// Въвежда извлечението. В месеца на началното салдо [totalIn]/[totalOut] са null.
  Future<CashBankStatement> addBankStatement(
      String churchId, DateTime month, double? totalIn, double? totalOut, double endBalance) async {
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-01';
    try {
      final row = await _db.rpc('cash_bank_statement', params: {
        'p_church': churchId,
        'p_month': iso(month),
        'p_in': totalIn,
        'p_out': totalOut,
        'p_end': endBalance,
      });
      final st = CashBankStatement.fromRow(Map<String, dynamic>.from(row as Map));
      await refresh();
      for (final id in [st.inEntry, st.outEntry]) {
        if (id == null) continue;
        final e = _cash.where((x) => x.id == id).firstOrNull;
        if (e != null && e.isPending) unawaited(_invokeNotify({'type': 'cash_pending', 'entry_id': e.id}));
      }
      return st;
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Сторнира цялото извлечение (и двата му записа).
  Future<void> reverseBankStatement(CashBankStatement st, String reason) async {
    try {
      await _db.rpc('cash_bank_statement_reverse', params: {'p_id': st.id, 'p_reason': reason});
      await refresh();
      for (final e in _cash.where((x) => x.isPending && (x.reverses == st.inEntry || x.reverses == st.outEntry))) {
        unawaited(_invokeNotify({'type': 'cash_pending', 'entry_id': e.id}));
      }
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  Future<void> saveCashSettings(String churchId, double limit, bool hasBank, {bool approvalsOff = false}) async {
    try {
      await _db.rpc('cash_save_settings',
          params: {'p_church': churchId, 'p_limit': limit, 'p_has_bank': hasBank, 'p_approvals_off': approvalsOff});
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Председателят дава или отнема право на свещеник.
  Future<void> setPermission(String churchId, String userId, String perm, bool on) async {
    try {
      await _db.rpc('set_member_permission',
          params: {'p_church': churchId, 'p_user': userId, 'p_perm': perm, 'p_on': on});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Сменя името, което виждат колегите.
  Future<void> updateFullName(String name) async {
    final n = name.trim();
    if (n.length < 2) throw AppError('Въведете име.');
    try {
      await _db.from('profiles').update({'full_name': n}).eq('id', currentUser!.id);
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Сменя сана (или го маха с null) и телефона за колегите.
  Future<void> setRankAndPhone(ClergyRank? rank, String phone) async {
    final ph = phone.trim();
    try {
      await _db
          .from('profiles')
          .update({'rank': rank?.code, 'phone': ph.isEmpty ? null : ph}).eq('id', currentUser!.id);
      await refresh();
    } on PostgrestException catch (e) {
      if (e.message.contains('phone')) throw AppError('Телефонът не изглежда правилен.');
      throw AppError(_friendly(e));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Church? get currentChurch =>
      myChurches.where((c) => c.id == currentChurchId).firstOrNull;

  bool isManagerOf(String churchId) => _members.any(
      (m) => m.churchId == churchId && m.userId == currentUser?.id && m.isManager);

  List<(AppUser, Membership)> membersOf(String churchId) => [
        for (final m in _members.where((m) => m.churchId == churchId && m.isActive))
          (
            _profiles.where((p) => p.id == m.userId).firstOrNull ??
                AppUser(id: m.userId, username: '', fullName: '—'),
            m
          ),
      ];

  Future<Church> createChurch(String name, String settlement, String municipality, {String? vicariateId}) async {
    try {
      final row = await _db.rpc(vicariateId == null ? 'create_church' : 'create_church_in', params: {
        'p_name': name.trim(),
        'p_settlement': settlement.trim(),
        'p_municipality': municipality.trim(),
        if (vicariateId != null) 'p_vicariate': vicariateId,
      });
      final c = Church.fromRow(Map<String, dynamic>.from(row as Map));
      await refresh();
      await selectChurch(c.id);
      unawaited(_invokeNotify({'type': 'creator_event', 'kind': 'new_church'}));
      return c;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Връща текст на грешка или null при успех.
  Future<String?> joinChurch(String code) async {
    final clean = code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length != 6) return 'Кодът е от 6 знака.';
    try {
      final row = await _db.rpc('join_church', params: {'p_code': clean});
      final c = Church.fromRow(Map<String, dynamic>.from(row as Map));
      await refresh();
      if (myChurches.any((x) => x.id == c.id)) {
        // Вече съм член на този храм.
        await selectChurch(c.id);
      } else {
        // Заявката чака одобрение – известяваме председателя.
        unawaited(_invokeNotify({'type': 'join_request', 'church_id': c.id}));
      }
      return null;
    } catch (e) {
      return _friendly(e);
    }
  }

  Future<void> selectChurch(String id) async {
    currentChurchId = id;
    await _prefs.setString(_kChurch, id);
    notifyListeners();
    unawaited(HomeWidgets.publish(this));
  }

  Future<String> regenerateCode(String churchId) async {
    try {
      final code = await _db.rpc('regenerate_join_code', params: {'p_church': churchId});
      _churches.firstWhere((c) => c.id == churchId).joinCode = code as String;
      notifyListeners();
      return code;
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Адрес и Булстат на храма (председателят или създателят).
  Future<void> setChurchInfo(String churchId, String address, String bulstat) async {
    try {
      await _db.rpc('church_set_info',
          params: {'p_church': churchId, 'p_address': address, 'p_bulstat': bulstat});
      final c = _churches.where((c) => c.id == churchId).firstOrNull;
      if (c != null) {
        final a = address.trim().replaceAll(RegExp(r'\s+'), ' ');
        final b = bulstat.replaceAll(RegExp(r'[^0-9]'), '');
        c.address = a.isEmpty ? null : a;
        c.bulstat = b.isEmpty ? null : b;
      }
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> removeMember(String churchId, String userId) async {
    try {
      await _db.rpc('remove_member', params: {'p_church': churchId, 'p_user': userId});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  // ------------------------------------------------------------------
  // Събития
  // ------------------------------------------------------------------
  /// Събитията, които текущият потребител вижда в текущия храм:
  /// своите (лични и споделени) и споделените от другите.
  List<ChurchEvent> get visibleEvents {
    final u = currentUser;
    if (u == null || currentChurchId == null) return [];
    return _events
        .where((e) =>
            e.churchId == currentChurchId &&
            (e.ownerId == u.id || e.assigneeId == u.id || e.shared) &&
            // моите непотвърдени са в картите „Моля, потвърдете“, не в календара
            !(e.assigneeId == u.id && e.ownerId != u.id && !e.isAccepted))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  List<ChurchEvent> eventsOn(DateTime day) => visibleEvents
      .where((e) =>
          e.startsAt.year == day.year &&
          e.startsAt.month == day.month &&
          e.startsAt.day == day.day)
      .toList();

  /// Моето следващо събитие (което аз ще извърша) в текущия храм.
  ChurchEvent? get nextEvent {
    final now = DateTime.now();
    return visibleEvents
        .where((e) =>
            e.assigneeId == currentUser?.id &&
            e.status == EventStatus.planned &&
            e.startsAt.isAfter(now))
        .firstOrNull;
  }

  /// Събитията на същия свещеник (във всички мои храмове), които се
  /// застъпват по време с [e]. Самото [e] не се брои.
  List<ChurchEvent> overlapsFor(ChurchEvent e) {
    final u = currentUser;
    if (u == null) return [];
    if (e.isCancelled) return [];
    final myChurchIds = myChurches.map((c) => c.id).toSet();
    return _events
        .where((x) =>
            x.id != e.id &&
            !x.isCancelled &&
            x.assigneeId == e.assigneeId &&
            myChurchIds.contains(x.churchId) &&
            x.overlaps(e))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  /// Други събития В ХРАМА по същото време (при друг свещеник) – храмът
  /// е зает. Събития извън храма не се броят.
  List<ChurchEvent> placeOverlapsFor(ChurchEvent e) {
    final u = currentUser;
    if (u == null || e.isCancelled) return [];
    return _events
        .where((x) =>
            x.id != e.id &&
            x.churchId == e.churchId &&
            !x.isCancelled &&
            (x.ownerId == u.id || x.assigneeId == u.id || x.shared) &&
            x.overlaps(e) &&
            // Архиерейската Литургия заема целия храм – засича се с всичко.
            (x.kind.occupiesChurch ||
                e.kind.occupiesChurch ||
                (!e.outsideChurch && !x.outsideChurch && x.assigneeId != e.assigneeId)))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  /// Заглавие на предупреждението за заетия храм.
  String placeOverlapTitle(ChurchEvent e, List<ChurchEvent> list) {
    if (e.kind.occupiesChurch) return 'По време на Архиерейската Литургия има записани събития';
    if (list.any((x) => x.kind.occupiesChurch)) return 'По това време е Архиерейска Литургия – храмът е зает';
    return 'Храмът е зает по това време';
  }

  /// Търсене в събитията на текущия храм: име, телефон, адрес, бележка,
  /// вид, свещеник. Предстоящите първи (най-близкото най-горе), после минали.
  List<ChurchEvent> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return [];
    final now = DateTime.now();
    final qDigits = q.replaceAll(' ', '');
    bool hit(ChurchEvent e) =>
        [e.forWhom, e.fullAddress, e.note, e.kind.label, priestName(e.assigneeId)]
            .any((f) => f.toLowerCase().contains(q)) ||
        (qDigits.isNotEmpty && e.phone.replaceAll(' ', '').contains(qDigits));
    final found = visibleEvents.where(hit).toList();
    final upcoming = found.where((e) => !e.startsAt.isBefore(now)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final past = found.where((e) => e.startsAt.isBefore(now)).toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return [...upcoming, ...past];
  }

  /// Последно въведените „за кого“ с техния телефон – за бързо попълване.
  List<(String, String)> recentContacts(String typed) {
    final t = typed.trim().toLowerCase();
    final seen = <String>{};
    final out = <(String, String)>[];
    final all = [..._events]..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    for (final e in all) {
      final name = e.forWhom.trim();
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      if (seen.contains(key)) continue;
      if (t.isNotEmpty && !key.contains(t)) continue;
      if (key == t) continue;
      seen.add(key);
      out.add((name, e.phone));
      if (out.length >= 6) break;
    }
    return out;
  }

  /// Копие на събитие за нова дата (записвам го аз).
  ChurchEvent copyDraft(ChurchEvent e) {
    final copy = e.copyAs(id: _uuid(), ownerId: currentUser!.id);
    if (!membersOf(e.churchId).any((m) => m.$1.id == copy.assigneeId)) {
      copy.assigneeId = currentUser!.id;
    }
    return copy;
  }

  // ------------------------------------------------------------------
  // Потвърждение на събитие, записано от колега
  // ------------------------------------------------------------------
  /// Събития, които чакат моето потвърждение (във всички мои храмове).
  List<ChurchEvent> get awaitingMyConfirmation {
    final u = currentUser;
    if (u == null) return [];
    final ids = myChurches.map((c) => c.id).toSet();
    return _events
        .where((e) => e.assigneeId == u.id && e.awaitsConfirmation && ids.contains(e.churchId))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  /// Моите откази, които чакат решение на председателя.
  List<ChurchEvent> get myDeclinesInReview {
    final u = currentUser;
    if (u == null) return [];
    return _events.where((e) => e.declinedById == u.id && e.isDeclined).toList();
  }

  /// Отказани събития за решение (вижда ги председателят).
  List<ChurchEvent> declinedForReview(String churchId) => isManagerOf(churchId)
      ? (_events.where((e) => e.churchId == churchId && e.isDeclined).toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt)))
      : [];

  ChurchEvent _merge(Map<String, dynamic> row) {
    final e = ChurchEvent.fromRow(row);
    _events.removeWhere((x) => x.id == e.id);
    _events.add(e);
    _rows[e.id] = row;
    return e;
  }

  final Set<String> _seenSent = {};

  /// Отбелязва „видяно“ на молба за потвърждение (веднъж; вижда се от
  /// записалия и председателя).
  Future<void> markSeen(ChurchEvent e) async {
    if (e.assigneeId != currentUser?.id || e.ownerId == e.assigneeId) return;
    if (e.seenAt != null || !_seenSent.add(e.id)) return;
    try {
      final t = await _db.rpc('mark_event_seen', params: {'p_event': e.id});
      if (t is String) {
        e.seenAt = DateTime.tryParse(t)?.toLocal();
        notifyListeners();
      }
    } catch (err) {
      _seenSent.remove(e.id);
      debugPrint('„Видяно“ не се записа: $err');
    }
  }

  /// Приемам или отказвам събитие, записано за мен.
  Future<void> respondAssignment(ChurchEvent e,
      {required bool accept, String reason = '', String? substituteId}) async {
    try {
      final row = await _db.rpc('respond_assignment', params: {
        'p_event': e.id,
        'p_accept': accept,
        'p_reason': reason.trim().isEmpty ? null : reason.trim(),
        'p_substitute': substituteId,
      });
      final saved = _merge(Map<String, dynamic>.from(row as Map));
      notifyListeners();
      if (accept && saved.status == EventStatus.planned) await Notifier.schedule(saved);
    } catch (err) {
      throw AppError(_friendly(err));
    }
    unawaited(_invokeNotify({
      'type': accept ? 'assignment_accepted' : 'assignment_declined',
      'event_id': e.id,
    }));
  }

  /// Председателят решава отказ: прехвърля на [assigneeId] или оставя на
  /// отказалия (ако [assigneeId] е той).
  Future<void> resolveDecline(ChurchEvent e, String assigneeId) async {
    final decliner = e.declinedById;
    try {
      final row = await _db.rpc('resolve_decline', params: {'p_event': e.id, 'p_assignee': assigneeId});
      _merge(Map<String, dynamic>.from(row as Map));
      notifyListeners();
    } catch (err) {
      throw AppError(_friendly(err));
    }
    if (assigneeId == decliner) {
      unawaited(_invokeNotify({'type': 'assignment_kept', 'event_id': e.id}));
    } else if (assigneeId != currentUser?.id) {
      unawaited(_invokeNotify({'type': 'event', 'event_id': e.id, 'change': 'created'}));
    }
    unawaited(rescheduleReminders());
  }

  // ------------------------------------------------------------------
  // Смяна на председателя
  // ------------------------------------------------------------------
  /// Храмове, в които ми предлагат да стана председател.
  List<Church> get chairOffers =>
      myChurches.where((c) => c.pendingChairId == currentUser?.id).toList();

  Future<void> proposeChair(String churchId, String userId) async {
    try {
      await _db.rpc('propose_chair', params: {'p_church': churchId, 'p_user': userId});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    unawaited(_invokeNotify({'type': 'chair_proposed', 'church_id': churchId}));
  }

  Future<void> cancelChairTransfer(String churchId) async {
    try {
      await _db.rpc('cancel_chair_transfer', params: {'p_church': churchId});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Приемам или отказвам председателството.
  Future<void> respondChair(String churchId, bool accept) async {
    final String? proposer;
    try {
      proposer = await _db.rpc('respond_chair', params: {'p_church': churchId, 'p_accept': accept}) as String?;
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    if (proposer != null) {
      unawaited(_invokeNotify({
        'type': 'chair_responded',
        'church_id': churchId,
        'proposer_id': proposer,
        'accepted': accept,
      }));
    }
  }

  // ------------------------------------------------------------------
  // Почивки
  // ------------------------------------------------------------------
  /// Моите заявки в храма (всички състояния), най-новите първи.
  LeaveRequest? leaveById(String id) => _leaves.where((l) => l.id == id).firstOrNull;

  List<LeaveRequest> myLeaves(String churchId) => _leaves
      .where((l) => l.churchId == churchId && l.userId == currentUser?.id)
      .toList()
    ..sort((a, b) => b.start.compareTo(a.start));

  /// Чакащи заявки за одобрение (вижда ги председателят).
  List<LeaveRequest> pendingLeaves(String churchId) => isManagerOf(churchId)
      ? (_leaves.where((l) => l.churchId == churchId && l.status == LeaveStatus.pending).toList()
        ..sort((a, b) => a.start.compareTo(b.start)))
      : [];

  /// Одобрените почивки в храма, които още не са минали.
  List<LeaveRequest> approvedLeaves(String churchId) {
    final today = DateTime.now();
    final d = DateTime(today.year, today.month, today.day);
    return _leaves
        .where((l) => l.churchId == churchId && l.status == LeaveStatus.approved && !l.end.isBefore(d))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Почивки в този ден: одобрените (всички), а председателят – и чакащите.
  List<LeaveRequest> leavesOn(String churchId, DateTime day) => _leaves
      .where((l) =>
          l.churchId == churchId &&
          l.covers(day) &&
          (l.status == LeaveStatus.approved ||
              (l.status == LeaveStatus.pending && (isManagerOf(churchId) || l.userId == currentUser?.id))))
      .toList();

  bool isOnLeave(String churchId, String userId, DateTime day) => _leaves.any((l) =>
      l.churchId == churchId &&
      l.userId == userId &&
      l.status == LeaveStatus.approved &&
      l.covers(day));

  Future<void> requestLeave(DateTime start, DateTime end, String note) async {
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    try {
      final row = await _db
          .from('leave_requests')
          .insert({
            'church_id': currentChurchId,
            'start_date': iso(start),
            'end_date': iso(end),
            'note': note.trim().isEmpty ? null : note.trim(),
          })
          .select()
          .single();
      final l = LeaveRequest.fromRow(row);
      _leaves.add(l);
      notifyListeners();
      unawaited(_invokeNotify({'type': 'leave_request', 'request_id': l.id}));
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> decideLeave(LeaveRequest l, bool approve, {String note = ''}) async {
    try {
      await _db.rpc('decide_leave', params: {
        'p_request': l.id,
        'p_approve': approve,
        'p_note': note.trim().isEmpty ? null : note.trim(),
      });
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    unawaited(_invokeNotify({'type': 'leave_decided', 'request_id': l.id}));
  }

  /// Решения по моите почивки, които още не съм видял („ОК“).
  List<LeaveRequest> leavesToAck(String churchId) {
    final me = currentUser?.id;
    return _leaves.where((l) {
      if (l.churchId != churchId || l.userId != me || l.decisionSeen) return false;
      if (l.status == LeaveStatus.pending) return false;
      final by = (l.status == LeaveStatus.ended || l.cutShort) ? l.endedBy : l.decidedBy;
      return by != null && by != me;
    }).toList();
  }

  Future<void> ackLeave(LeaveRequest l) async {
    try {
      await _db.rpc('leave_ack', params: {'p_request': l.id});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Мои записи в касата, върнати от другия, които още не съм видял.
  List<CashEntry> cashReturnsToAck(String churchId) => _cash
      .where((e) => e.churchId == churchId && e.createdBy == currentUser?.id && e.isReturned && !e.returnSeen)
      .toList();

  Future<void> ackCashReturn(CashEntry e) async {
    try {
      await _db.rpc('cash_return_ack', params: {'p_entry': e.id});
      await refresh();
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  /// Председателят прекратява одобрена почивка: непочналата се отменя
  /// цялата, течащата приключва вчера. Свещеникът получава известие.
  Future<void> endLeave(LeaveRequest l, String note) async {
    try {
      await _db.rpc('end_leave', params: {'p_request': l.id, 'p_note': note.trim().isEmpty ? null : note.trim()});
      await refresh();
    } catch (e) {
      throw AppError(_friendly(e));
    }
    unawaited(_invokeNotify({'type': 'leave_ended', 'request_id': l.id}));
  }

  /// Оттегля (своя чакаща) или отменя (председателят – всяка) заявка.
  Future<void> cancelLeave(LeaveRequest l) async {
    try {
      await _db.rpc('cancel_leave', params: {'p_request': l.id});
      _leaves.removeWhere((x) => x.id == l.id);
      notifyListeners();
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Отбелязва събитието като проведено, отменено или пак предстоящо.
  Future<void> setStatus(ChurchEvent e, EventStatus status) async {
    final old = e.status;
    e.status = status;
    try {
      await saveEvent(e);
    } on AppError {
      e.status = old;
      rethrow;
    }
    // Проведено кръщене/венчавка движи склада на сървъра – обновяваме.
    if (stockForEvent(e.kind).isNotEmpty) unawaited(refresh());
  }

  String churchName(String churchId) =>
      _churches.where((c) => c.id == churchId).firstOrNull?.name ?? '';

  ChurchEvent? eventById(String id) => _events.where((e) => e.id == id).firstOrNull;

  String ownerName(ChurchEvent e) =>
      _profiles.where((u) => u.id == e.ownerId).firstOrNull?.fullName ?? '';

  /// Името на свещеника (за падащото меню и календара).
  String priestName(String userId) =>
      _profiles.where((u) => u.id == userId).firstOrNull?.fullName ?? '';

  bool isMine(ChurchEvent e) => e.assigneeId == currentUser?.id;

  /// Свещениците на храма по реда на присъединяване (председателят обикновено е пръв).
  /// Без канцеларията – тя не е свещеник (не дежури, не получава служби).
  List<(AppUser, Membership)> priestsOf(String churchId) =>
      membersOf(churchId).where((x) => !x.$2.isOffice).toList()..sort((a, b) => a.$2.joinedAt.compareTo(b.$2.joinedAt));

  /// Профилите „Канцелария“ на храма.
  List<(AppUser, Membership)> officeOf(String churchId) => membersOf(churchId).where((x) => x.$2.isOffice).toList();

  /// Аз ли съм „Канцелария“ в храма.
  bool isOfficeIn(String churchId) =>
      _members.any((m) => m.churchId == churchId && m.userId == currentUser?.id && m.isActive && m.isOffice);

  /// Какво ще се промени, ако профилът стане канцелария: дежурства и служби.
  Future<Map<String, dynamic>> officePreview(String churchId, String userId) async {
    try {
      final r = await _db.rpc('office_preview', params: {'p_church': churchId, 'p_user': userId});
      return Map<String, dynamic>.from(r as Map);
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  Future<void> setMemberOffice(String churchId, String userId, bool on) async {
    try {
      final r = await _db.rpc('set_member_office', params: {'p_church': churchId, 'p_user': userId, 'p_on': on});
      final m = Map<String, dynamic>.from(r as Map);
      await refresh();
      await _dutyNotify(m['logs']);
      for (final id in (m['events'] as List? ?? const [])) {
        unawaited(_invokeNotify({'type': 'event', 'event_id': id, 'change': 'created'}));
      }
    } catch (e) {
      throw AppError(_friendly(e));
    }
  }

  /// Пореден номер на свещеника в храма – по него се избира цветът му.
  int priestIndex(String churchId, String userId) {
    final i = priestsOf(churchId).indexWhere((p) => p.$1.id == userId);
    return i < 0 ? 7 : i;
  }

  /// Различните свещеници със събития в деня (за цветните точки).
  List<String> priestsOn(DateTime day) {
    final ids = <String>[];
    for (final e in eventsOn(day)) {
      if (!ids.contains(e.assigneeId)) ids.add(e.assigneeId);
    }
    return ids;
  }

  /// Редактират записалият и свещеникът, за когото е събитието.
  bool canEdit(ChurchEvent e) =>
      e.ownerId == currentUser?.id || e.assigneeId == currentUser?.id;

  /// Трият записалият и председателят (споделени събития).
  bool canDelete(ChurchEvent e) =>
      e.ownerId == currentUser?.id || (e.shared && isManagerOf(e.churchId));

  /// Населеното място на храма (за адреса по подразбиране и картата).
  String churchSettlement(String churchId) =>
      _churches.where((c) => c.id == churchId).firstOrNull?.settlement ?? '';

  ChurchEvent newEventDraft(DateTime day) {
    final now = DateTime.now();
    final start = DateTime(day.year, day.month, day.day,
        day.year == now.year && day.month == now.month && day.day == now.day
            ? (now.hour + 1).clamp(0, 23)
            : 10);
    return ChurchEvent(
      id: _uuid(),
      ownerId: currentUser!.id,
      churchId: currentChurchId!,
      kind: EventKind.krashtene,
      startsAt: start,
      durationMinutes: EventKind.krashtene.defaultMinutes,
    );
  }

  // ------------------------------------------------------------------
  // Архиерейска Литургия: потвърждения от всички свещеници в храма
  // ------------------------------------------------------------------
  Map<String, DateTime> confirmationsFor(String eventId) => _confirmations[eventId] ?? const {};

  /// Потвърдил ли е свещеникът (записалият се брои за потвърдил).
  bool hasConfirmed(ChurchEvent e, String userId) =>
      e.ownerId == userId || confirmationsFor(e.id).containsKey(userId);

  /// Предстоящи Архиерейски Литургии, които още не съм потвърдил.
  List<ChurchEvent> get archieraticToConfirm {
    final me = currentUser?.id;
    if (me == null) return [];
    final now = DateTime.now();
    return _events
        .where((e) =>
            e.kind.occupiesChurch &&
            e.shared &&
            !e.isCancelled &&
            e.endsAt.isAfter(now) &&
            myChurches.any((c) => c.id == e.churchId) &&
            !hasConfirmed(e, me))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  Future<void> confirmEvent(ChurchEvent e) async {
    try {
      final t = await _db.rpc('confirm_event', params: {'p_event': e.id});
      (_confirmations[e.id] ??= {})[currentUser!.id] =
          t == null ? DateTime.now() : DateTime.parse(t as String).toLocal();
      notifyListeners();
    } catch (err) {
      throw AppError(_friendly(err));
    }
    unawaited(_invokeNotify({'type': 'event_confirmed', 'event_id': e.id}));
  }

  /// Записва събитието на сървъра. При грешка хвърля [AppError].
  Future<void> saveEvent(ChurchEvent e) async {
    // Архиерейската Литургия е за целия храм: споделена, без отделен свещеник.
    if (e.kind.occupiesChurch) {
      e.shared = true;
      e.assigneeId = e.ownerId;
    }
    // Събитие за колега винаги е споделено с храма.
    if (e.assigneeId != e.ownerId) e.shared = true;
    final before = _rows[e.id];
    try {
      final row = await _db.from('events').upsert(e.toRow()).select().single();
      final saved = ChurchEvent.fromRow(row);
      _events.removeWhere((x) => x.id == saved.id);
      _events.add(saved);
      _rows[saved.id] = row;
      notifyListeners();
      if (isMine(saved) && saved.status == EventStatus.planned) {
        await Notifier.schedule(saved);
      } else {
        await Notifier.cancel(saved.id);
      }
      if (saved.kind.occupiesChurch) {
        // Нова Архиерейска Литургия → известие до всички свещеници в храма.
        if (before == null || before['kind'] != saved.kind.name) {
          unawaited(_invokeNotify({'type': 'church_event', 'event_id': saved.id}));
        }
      } else {
        unawaited(_notifyAssignee(saved, before));
      }
    } catch (err) {
      // Връщаме копието от сървъра, ако формулярът вече е променил обекта.
      unawaited(refresh());
      throw AppError(_friendly(err));
    }
  }

  /// Праща push на колегата, ако записвам събитие за него или сменям
  /// нещо важно (свещеник, дата, час, вид).
  Future<void> _notifyAssignee(ChurchEvent saved, Map<String, dynamic>? before) async {
    if (saved.ownerId != currentUser?.id || saved.assigneeId == currentUser?.id) return;
    final String change;
    if (before == null || before['assignee_id'] != saved.assigneeId) {
      change = 'created';
    } else if (before['starts_at'] != _rows[saved.id]?['starts_at'] ||
        before['kind'] != saved.kind.name ||
        before['duration_minutes'] != saved.durationMinutes) {
      change = 'updated';
    } else {
      return;
    }
    await _invokeNotify({'type': 'event', 'event_id': saved.id, 'change': change});
  }

  /// Изтрива събитието на сървъра. При грешка хвърля [AppError].
  Future<void> deleteEvent(String id) async {
    try {
      final deleted = await _db.from('events').delete().eq('id', id).select();
      if (deleted.isEmpty) throw AppError('Нямате права да изтриете това събитие.');
      _events.removeWhere((e) => e.id == id);
      notifyListeners();
      await Notifier.cancel(id);
    } on AppError {
      rethrow;
    } catch (err) {
      throw AppError(_friendly(err));
    }
  }

  // ------------------------------------------------------------------
  // Настройки
  // ------------------------------------------------------------------
  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    await _prefs.setInt(_kTheme, m.index);
    notifyListeners();
  }

  /// С какво се отваря Кайрос: false – Календар (по подразбиране), true – Начало.
  bool startHome = false;

  /// Кой е в митрополията и има храм: от къде да започва Кайрос.
  bool get startsInMetro => startMetro ?? isMetropolitan;

  Future<void> setStartMetro(bool v) async {
    startMetro = v;
    metroMode = v;
    await _prefs.setBool(_kStartMetro, v);
    notifyListeners();
  }

  Future<void> setStartHome(bool v) async {
    startHome = v;
    await _prefs.setBool(_kStartTab, v);
    notifyListeners();
  }

  Future<void> setTextScale(double s) async {
    textScale = s;
    await _prefs.setDouble(_kTextScale, s);
    notifyListeners();
  }
}

/// Дава достъп до AppState от всеки екран: AppScope.of(context).
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Без абониране за промени (за бутони и действия).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
