import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/feature_help.dart';
import '../core/green_glass.dart';
import '../widgets/native_ui.dart';
import '../widgets/feature_guidance.dart';
import '../widgets/glass_components.dart';
import '../widgets/skin_art.dart';
import '../core/skin_theme.dart';
import '../widgets/editorial_layouts.dart';
import '../widgets/bold_layouts.dart';
import '../widgets/future_tech_layouts.dart';

class NativeAuth extends StatefulWidget {
  const NativeAuth(this.api, {super.key, this.initialMode = 'login'});

  final ApiClient api;
  final String initialMode;

  @override
  State<NativeAuth> createState() => _NativeAuthState();
}

class _NativeAuthState extends State<NativeAuth> {
  final email = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  final name = TextEditingController();
  final resetLink = TextEditingController();
  late String mode = widget.initialMode == 'register' ? 'register' : 'login';
  bool busy = false;
  bool hidden = true;
  bool welcome = true;
  String? message;

  bool get login => mode == 'login';
  bool get register => mode == 'register';
  bool get reset => mode == 'reset';
  bool get changePassword => mode == 'change';
  bool get confirming => register || changePassword;

  String get title => switch (mode) {
    'register' => 'Create your account',
    'reset' => 'Reset your password',
    'change' => 'Choose a new password',
    _ => 'Welcome back!',
  };

  String get subtitle => switch (mode) {
    'register' => 'Use this account on the NOUN Update website and in the app.',
    'reset' => 'We’ll send a reset link to the email on your Central Account.',
    'change' => 'Paste the link from your email or open it on the website.',
    _ => 'Sign in with your NOUN Update account.',
  };

  String get action => switch (mode) {
    'register' => 'Create account',
    'reset' => 'Email reset link',
    'change' => 'Change password',
    _ => 'Sign in',
  };

  void _switch(String next, {String? feedback}) {
    password.clear();
    confirm.clear();
    resetLink.clear();
    setState(() {
      mode = next;
      message = feedback;
      welcome = false;
      hidden = true;
    });
  }

  String? _tokenFromLink(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        !const {'nounupdate.com', 'www.nounupdate.com'}.contains(uri.host) ||
        uri.path != '/account/reset-password.php' ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != 443))
      return null;
    final token = uri.queryParameters['token'];
    return token != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(token)
        ? token
        : null;
  }

  Future<void> submit() async {
    if (busy) return;
    final identifier = email.text.trim();
    final pwd = password.text;
    final token = changePassword ? _tokenFromLink(resetLink.text) : null;
    void invalid(String text) => setState(() => message = text);
    if (!changePassword && identifier.isEmpty)
      return invalid('Enter your email or matric number.');
    if (register &&
        (name.text.trim().isEmpty ||
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(identifier))) {
      return invalid('Enter your name and a valid email address.');
    }
    if (changePassword && token == null)
      return invalid('Paste the full reset link from the NOUN Update email.');
    if (login && pwd.isEmpty) return invalid('Enter your password.');
    if (confirming && pwd.length < 8)
      return invalid('Use at least eight characters for your password.');
    if (confirming && pwd != confirm.text)
      return invalid('The passwords do not match.');

    final generation = widget.api.sessionGeneration;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final path = switch (mode) {
        'register' => '/auth/register',
        'reset' => '/auth/reset-request',
        'change' => '/auth/reset-finish',
        _ => '/auth/login',
      };
      final details = switch (mode) {
        'register' => {
          'email': identifier,
          'password': pwd,
          'name': name.text.trim(),
        },
        'reset' => {'email': identifier},
        'change' => {'token': token, 'password': pwd},
        _ => {'email': identifier, 'password': pwd},
      };
      final data = unpack(await widget.api.postJson(path, details));
      if (!mounted || generation != widget.api.sessionGeneration) return;
      if (reset) {
        _switch(
          'change',
          feedback:
              data['message'] as String? ??
              'Check your email for the reset link.',
        );
      } else if (confirming) {
        _switch(
          'login',
          feedback:
              data['message'] as String? ??
              'Sign in with your NOUN Update account.',
        );
      } else {
        final access = data['access_token'];
        final refresh = data['refresh_token'];
        if (access is! String || access.isEmpty || refresh is! String) {
          throw const ApiException(
            'The Central Account did not return a sign-in session.',
          );
        }
        await widget.api.saveSession(
          accessToken: access,
          refreshToken: refresh,
        );
        if (mounted) {
          TextInput.finishAutofillContext(shouldSave: true);
          Navigator.pop(context, true);
        }
      }
    } catch (error) {
      if (mounted)
        setState(
          () => message = error is ApiException
              ? error.message
              : 'Could not connect to your account. Please try again.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Widget> _fields() => [
    if (register) ...[
      TextField(
        controller: name,
        enabled: !busy,
        autofillHints: const [AutofillHints.name],
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Full name',
          prefixIcon: Icon(Icons.person_outline),
        ),
      ),
      const SizedBox(height: 10),
    ],
    if (changePassword)
      TextField(
        controller: resetLink,
        enabled: !busy,
        autocorrect: false,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          labelText: 'Reset link',
          prefixIcon: Icon(Icons.link_rounded),
        ),
      )
    else
      TextField(
        controller: email,
        enabled: !busy,
        autocorrect: false,
        keyboardType: TextInputType.emailAddress,
        autofillHints: register
            ? const [AutofillHints.email]
            : const [AutofillHints.username],
        textInputAction: reset ? TextInputAction.done : TextInputAction.next,
        onSubmitted: reset ? (_) => submit() : null,
        decoration: InputDecoration(
          labelText: register ? 'Email address' : 'Email or matric number',
          prefixIcon: const Icon(Icons.mail_outline_rounded),
        ),
      ),
    if (!reset) ...[
      const SizedBox(height: 10),
      TextField(
        controller: password,
        enabled: !busy,
        obscureText: hidden,
        autofillHints: login
            ? const [AutofillHints.password]
            : const [AutofillHints.newPassword],
        textInputAction: confirming
            ? TextInputAction.next
            : TextInputAction.done,
        onSubmitted: login ? (_) => submit() : null,
        decoration: InputDecoration(
          labelText: changePassword ? 'New password' : 'Password',
          helperText: confirming ? 'Use at least eight characters' : null,
          prefixIcon: const Icon(Icons.lock_outline_rounded),
          suffixIcon: IconButton(
            tooltip: hidden ? 'Show password' : 'Hide password',
            onPressed: () => setState(() => hidden = !hidden),
            icon: Icon(
              hidden
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ),
      ),
    ],
    if (confirming) ...[
      const SizedBox(height: 10),
      TextField(
        controller: confirm,
        enabled: !busy,
        obscureText: hidden,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => submit(),
        decoration: const InputDecoration(
          labelText: 'Confirm password',
          prefixIcon: Icon(Icons.lock_outline_rounded),
        ),
      ),
    ],
    if (message != null)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Semantics(liveRegion: true, child: Text(message!)),
      ),
  ];

  List<Widget> _actions({required bool glass}) => [
    const SizedBox(height: 14),
    if (glass)
      GlassAction(
        label: busy ? 'Please wait…' : action,
        onPressed: busy ? null : submit,
      )
    else
      FilledButton(
        onPressed: busy ? null : submit,
        child: Text(busy ? 'Please wait…' : action),
      ),
    if (login) ...[
      TextButton(
        onPressed: busy ? null : () => _switch('reset'),
        child: const Text('Forgot password?'),
      ),
      TextButton(
        onPressed: busy ? null : () => _switch('register'),
        child: const Text('Create an account'),
      ),
    ] else ...[
      if (changePassword)
        TextButton(
          onPressed: busy ? null : () => _switch('reset'),
          child: const Text('Request another reset link'),
        ),
      TextButton(
        onPressed: busy ? null : () => _switch('login'),
        child: const Text('Back to sign in'),
      ),
    ],
    if (Navigator.canPop(context))
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Continue as guest'),
      ),
    TextButton.icon(
      onPressed: busy ? null : () => showFeatureGuide(context,guideForService('sign-in')!),
      icon: const Icon(Icons.help_outline_rounded),
      label: const Text('Help with signing in'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final skin = SkinTokens.of(context).skin;
    final glass = GreenGlass.of(context) != null;
    if (glass) {
      return Scaffold(
        body: SkinBackdrop(
          child: SafeArea(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(
                    width: double.infinity,
                    height: 177,
                    child: GlassWaves(),
                  ),
                ),
                AutofillGroup(
                  onDisposeAction: AutofillContextAction.cancel,
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      23,
                      MediaQuery.sizeOf(context).height < 730 ? 33 : 61,
                      23,
                      40,
                    ),
                    children: [
                      const Center(child: BrandLogo(size: 141)),
                      const SizedBox(height: 17),
                      Text(
                        title,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontSize: 27,
                              fontWeight: FontWeight.w800,
                              height: 1.12,
                            ),
                      ),
                      const SizedBox(height: 5),
                      Text(subtitle, style: TextStyle(color: nuMuted(context))),
                      const SizedBox(height: 20),
                      ..._fields(),
                      ..._actions(glass: true),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (welcome && login) {
      void signIn() => setState(() => welcome = false);
      void create() => _switch('register');
      void guest() => Navigator.pop(context);
      if (skin == AppSkin.futureTech)
        return TechWelcome(onLogin: signIn, onRegister: create, onGuest: guest);
      if (skin == AppSkin.boldPremium)
        return BoldWelcome(onLogin: signIn, onRegister: create, onGuest: guest);
      if (skin == AppSkin.elegantEditorial)
        return EditorialWelcome(
          onLogin: signIn,
          onRegister: create,
          onGuest: guest,
        );
    }
    return NuPage(
      title: 'Your student space',
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            if (skin.isPremium)
              SkinHero(login: true, title: title, subtitle: subtitle)
            else
              StudentHero(
                title: title,
                height: MediaQuery.textScalerOf(context).scale(16) > 20
                    ? 300
                    : 245,
              ),
            Container(
              transform: Matrix4.translationValues(0, -18, 0),
              padding: const EdgeInsets.fromLTRB(20, 23, 20, 18),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!skin.isPremium) ...[
                    Text(subtitle),
                    const SizedBox(height: 12),
                  ],
                  ..._fields(),
                  ..._actions(glass: false),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    confirm.dispose();
    name.dispose();
    resetLink.dispose();
    super.dispose();
  }
}

class NativeProfile extends StatefulWidget {
  const NativeProfile({super.key, required this.api, required this.name});
  final ApiClient api;
  final String name;
  @override
  State<NativeProfile> createState() => _NativeProfileState();
}

class _NativeProfileState extends State<NativeProfile> {
  final name = TextEditingController(),
      programme = TextEditingController(),
      level = TextEditingController(),
      matric = TextEditingController();
  bool loading = true, busy = false;
  Object? error;
  @override
  void initState() {
    super.initState();
    name.text = widget.name;
    load();
  }

  @override
  void dispose() {
    name.dispose();
    programme.dispose();
    level.dispose();
    matric.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final d = unpack(await widget.api.getJson('/profile'));
      if (mounted)
        setState(() {
          programme.text = '${d['programme'] ?? ''}';
          level.text = '${d['level'] ?? ''}';
          matric.text = '${d['matric_number'] ?? ''}';
          loading = false;
          error = null;
        });
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await widget.api.postJson('/profile', {
        'name': name.text,
        'programme': programme.text,
        'level': level.text,
        'matric_number': matric.text,
      });
      if (mounted) {
        nuMessage(context, 'Profile saved.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) nuMessage(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
    title: 'Profile details',
    child: ListView(
      padding: EdgeInsets.all(22),
      children: [
        if (error != null)
          AsyncError(error!, load)
        else if (loading)
          LinearProgressIndicator(),
        NuTitle('About you'),
        for (final field in [
          (name, 'Full name'),
          (programme, 'Programme'),
          (level, 'Level'),
          (matric, 'Matric number'),
        ])
          Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: TextField(
              controller: field.$1,
              enabled: !loading,
              decoration: InputDecoration(labelText: field.$2),
            ),
          ),
        Text(
          'Your matric number is profile information. Continue using your email to sign in.',
        ),
        SizedBox(height: 20),
        FilledButton(
          onPressed: busy || loading ? null : save,
          child: Text('Save profile'),
        ),
      ],
    ),
  );
}
