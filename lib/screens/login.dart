import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'register.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _show = false;
  bool _remember = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = AppScope.read(context);
    _remember = s.rememberMe;
    _user.text = s.lastUsername;
  }

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err =
        await AppScope.read(context).login(_user.text, _pass.text, remember: _remember);
    // При успешен вход телефонът (Google или Samsung Pass) предлага да запази паролата.
    if (err == null) TextInput.finishAutofillContext();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  void _forgot() {
    showDialog<void>(
      context: context,
      builder: (ctx) => const AlertDialog(
        title: Text('Забравена парола'),
        content: Text(
          'Обадете се на председателя на вашия храм.\n\n'
          'Той ще ви даде временна парола (от „Свещеници“ → вашето име). '
          'Влезте с нея и приложението ще ви помоли да изберете нова.',
          style: TextStyle(fontSize: 17),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      body: SafeArea(
        child: AutofillGroup(
          child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
          children: [
            // Знакът на Кайрос (на мястото на предишния знак с календар).
            Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                label: 'Кайрос',
                image: true,
                child: Image.asset('assets/logo-kairos.png', width: 76, height: 76),
              ),
            ),
            const SizedBox(height: 14),
            Text('Кайрос · тестова версия',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.textMuted)),
            const SizedBox(height: 14),
            const Text('Добре дошли',
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
            const SizedBox(height: 4),
            Text('Влезте, за да видите календара си.',
                style: TextStyle(fontSize: 17, color: p.textMuted)),
            const SizedBox(height: 24),
            const FieldLabel('Потребителско име или имейл'),
            TextField(
              controller: _user,
              autofillHints: const [AutofillHints.username],
              textInputAction: TextInputAction.next,
              autocorrect: false,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 14),
            const FieldLabel('Парола'),
            TextField(
              controller: _pass,
              obscureText: !_show,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _login(),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                suffixIcon: IconButton(
                  tooltip: _show ? 'Скрий паролата' : 'Покажи паролата',
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _remember = !_remember),
                    child: Row(children: [
                      Checkbox(
                        value: _remember,
                        onChanged: (v) => setState(() => _remember = v ?? true),
                      ),
                      const Flexible(
                        child: Text('Запомни ме',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      ),
                    ]),
                  ),
                ),
                TextButton(onPressed: _forgot, child: const Text('Забравена парола?')),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(_error!,
                    style: TextStyle(
                        fontSize: 16,
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600)),
              ),
            FilledButton(
              onPressed: _busy ? null : _login,
              child: const Text('Вход'),
            ),
            const SizedBox(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Нямате профил?', style: TextStyle(fontSize: 16, color: p.textMuted)),
                TextButton(
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => const RegisterScreen())),
                  child: const Text('Регистрация'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Center(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.info_outline_rounded),
                label: const Text('Какво е Кайрос?'),
                onPressed: () => _showAbout(context),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

/// „Какво е Кайрос?“ – кратко представяне за новите хора.
void _showAbout(BuildContext context) {
  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final p = Palette.of(ctx);
      const big = TextStyle(fontSize: 17.5, height: 1.45);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Кайрос', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
            Text('Храмът ви – в джоба.',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: p.primary)),
            const SizedBox(height: 16),
            const Text(
                'Службите, дежурствата, почивките, касата и разговорите между отците – на едно място и винаги актуални.',
                style: big),
            const SizedBox(height: 12),
            const Text('Без тетрадки. Без „кой беше дежурен?“. Без звънене.', style: big),
            const SizedBox(height: 12),
            const Text('Председателят създава храма, колегите влизат с кода – и сте готови.', style: big),
            const SizedBox(height: 22),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterScreen()));
              },
              child: const Text('Регистрация'),
            ),
            const SizedBox(height: 6),
            Center(child: TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Затвори'))),
          ]),
        ),
      );
    },
  );
}
