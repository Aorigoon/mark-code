import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/settings_ui.dart';
import '../../core/widgets/sheet_ui.dart';
import '../../services/account_deletion.dart';
import '../../services/profile_details.dart';
import '../../services/profile_store.dart';
import '../auth/auth_service.dart';
import 'profile/profile_sheets.dart';
import 'settings_screen.dart' show ProfileAvatar;

/// Settings > Profile: name, nickname (what Mark calls you), birthday,
/// email, phone, home, work, family, interests, pets. Every field saves as
/// you type and is shared with the AI (see [ProfileDetails]).
///
/// Cards are solid, not glass: white in light mode, black in dark mode.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _p = ProfileDetails.instance;

  @override
  void initState() {
    super.initState();
    _p.addListener(_changed);
    ProfileStore.instance.addListener(_changed);
    _p.load();
  }

  @override
  void dispose() {
    _p.removeListener(_changed);
    ProfileStore.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _pickBirthday() async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final current = DateTime.tryParse(_p.birthday);
    final d = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime(now.year - 20, 1, 1),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Your birthday',
    );
    if (d == null) return;
    String two(int v) => v.toString().padLeft(2, '0');
    await _p.set('birthday', '${d.year}-${two(d.month)}-${two(d.day)}');
  }

  Future<void> _pickDialCode() async {
    FocusScope.of(context).unfocus();
    final code = await showMuiSheet<String>(
      context,
      maxHeightFactor: 0.7,
      builder: (ctx) => SafeArea(
        child: SheetListView(
          title: 'Country code',
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          children: [
            SheetCard(
              children: [
                for (final c in _countries)
                  SheetRow(
                    leading: Text(c.$1, style: const TextStyle(fontSize: 22)),
                    title: c.$2,
                    selected: c.$3 == _p.dialCode,
                    trailing: Text(c.$3, style: TextStyle(fontSize: 15, color: AppColors.textSecondary)),
                    onTap: () => Navigator.pop(ctx, c.$3),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (code != null) await _p.set('dialCode', code);
  }

  Future<void> _pickAvatar() async {
    FocusScope.of(context).unfocus();
    final store = ProfileStore.instance;
    final choice = await showMuiSheet<String>(
      context,
      maxHeightFactor: 0.5,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetLabel('Profile photo'),
              SheetCard(
                children: [
                  SheetRow(
                    leading: Icon(Icons.photo_library_outlined, size: 22, color: AppColors.textPrimary),
                    title: 'Choose from gallery',
                    onTap: () => Navigator.pop(ctx, 'gallery'),
                  ),
                  SheetRow(
                    leading: Icon(Icons.photo_camera_outlined, size: 22, color: AppColors.textPrimary),
                    title: 'Take a photo',
                    onTap: () => Navigator.pop(ctx, 'camera'),
                  ),
                  if (store.avatar.value != null)
                    SheetRow(
                      leading: const Icon(Icons.delete_outline_rounded, size: 22, color: AppColors.danger),
                      title: 'Remove photo',
                      onTap: () => Navigator.pop(ctx, 'remove'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null) return;
    if (choice == 'remove') {
      await store.removeAvatar();
      return;
    }
    try {
      final x = await ImagePicker().pickImage(
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 88,
      );
      if (x != null) await store.setAvatar(x.path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open photos.')));
    }
  }

  String _birthdayLabel() {
    final d = DateTime.tryParse(_p.birthday);
    if (d == null) return '';
    const m = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${m[d.month - 1]} ${d.day}, ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final name = ProfileStore.instance.value;
    final email = AuthService.instance.user?.email ?? '';
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Theme(
        data: Theme.of(context).copyWith(
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
        ),
        child: MuiPage(
          title: 'Profile',
          children: [
            // Header: avatar, name, email.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
              child: Column(
                children: [
                  _EditableAvatar(name: name, onTap: _pickAvatar),
                  const SizedBox(height: 12),
                  Text(
                    _p.callName.isEmpty ? 'Your profile' : _p.callName,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.4,
                    ),
                  ),
                  if (email.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(email, style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                  ],
                ],
              ),
            ),
            _SolidCard(
              children: [
                _Field(
                  label: 'Nickname',
                  value: _p.nickname,
                  hint: 'What should Mark call you?',
                  capitalization: TextCapitalization.words,
                  onSave: (v) => _p.set('nickname', v),
                ),
                _TapRow(label: 'Birthday', value: _birthdayLabel(), hint: 'Add birthday', onTap: _pickBirthday),
              ],
            ),
            _SolidCard(
              children: [
                _TapRow(label: 'Email', value: email, hint: 'Not signed in'),
                _PhoneRow(
                  dialCode: _p.dialCode,
                  phone: _p.phone,
                  onPickCode: _pickDialCode,
                  onSave: (v) => _p.set('phone', v),
                ),
                _Field(
                  label: 'Home',
                  value: _p.home,
                  hint: 'Street, City, Postcode',
                  maxLines: 3,
                  capitalization: TextCapitalization.words,
                  onSave: (v) => _p.set('home', v),
                ),
                _WorkRow(
                  title: _p.jobTitle,
                  company: _p.company,
                  onTitle: (v) => _p.set('jobTitle', v),
                  onCompany: (v) => _p.set('company', v),
                ),
              ],
            ),
            _SolidCard(
              children: [
                _Field(
                  label: 'Family',
                  value: _p.family,
                  hint: 'e.g. Partner, 2 kids',
                  capitalization: TextCapitalization.sentences,
                  onSave: (v) => _p.set('family', v),
                ),
                _Field(
                  label: 'Interests',
                  value: _p.interests,
                  hint: 'e.g. Coding, Cricket',
                  capitalization: TextCapitalization.sentences,
                  onSave: (v) => _p.set('interests', v),
                ),
                _TapRow(
                  label: 'Pet',
                  value: _p.pets,
                  hint: 'Add pet',
                  onTap: () async {
                    FocusScope.of(context).unfocus();
                    final v = await showPetsSheet(context, _p.pets);
                    if (v != null) await _p.set('pets', v);
                  },
                ),
                _Field(
                  label: 'Pet name',
                  value: _p.petName,
                  hint: 'What is your pet called?',
                  capitalization: TextCapitalization.words,
                  onSave: (v) => _p.set('petName', v),
                ),
              ],
            ),
            if (AuthService.instance.signedIn) const _DeleteAccountButton(),
            ListenableBuilder(
              listenable: AccountDeletion.instance,
              builder: (context, _) {
                final d = AccountDeletion.instance;
                final at = d.deleteAt;
                final scheduled = AuthService.instance.signedIn && at != null && !d.busy;
                return Padding(
                  padding: EdgeInsets.fromLTRB(scheduled ? 24 : 28, 2, scheduled ? 24 : 28, 28),
                  child: Text(
                    scheduled
                        ? 'Your account will be deleted on ${_deleteDate(at)}. You can cancel until then.'
                        : 'Mark uses this to talk to you the way you like. It stays on your phone.',
                    textAlign: scheduled ? TextAlign.start : TextAlign.center,
                    style: TextStyle(fontSize: 13.5, height: 1.35, color: AppColors.textTertiary),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ parts

String _deleteDate(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final min = d.minute.toString().padLeft(2, '0');
  return '${m[d.month - 1]} ${d.day}, ${d.year}, $h:$min ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// Avatar on the Profile header; tap to set or change the photo.
class _EditableAvatar extends StatelessWidget {
  final String name;
  final VoidCallback onTap;
  const _EditableAvatar({required this.name, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        ProfileAvatar(size: 84, name: name, square: true),
        Positioned(
          right: -4,
          bottom: -4,
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: solidCardColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.ink.withValues(alpha: 0.12), width: 0.8),
            ),
            child: Icon(Icons.photo_camera_outlined, size: 17, color: AppColors.textPrimary),
          ),
        ),
      ],
    ),
  );
}

/// Glass "Delete Account" at the bottom of Profile, one fixed-height line.
/// Tap: "Scheduling deletion..." for a moment, then "Cancel Account
/// Deletion" (the date is shown under the button, not inside it).
class _DeleteAccountButton extends StatefulWidget {
  const _DeleteAccountButton();

  @override
  State<_DeleteAccountButton> createState() => _DeleteAccountButtonState();
}

class _DeleteAccountButtonState extends State<_DeleteAccountButton> {
  final _d = AccountDeletion.instance;

  @override
  void initState() {
    super.initState();
    _d.load();
  }

  Future<void> _tap() async {
    if (_d.busy) return;
    final scheduled = _d.scheduled;
    try {
      // Show the in-progress label for at least half a second.
      await Future.wait([
        scheduled ? _d.cancel() : _d.request(),
        Future<void>.delayed(const Duration(milliseconds: 500)),
      ]);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            scheduled
                ? 'Could not cancel. Check your internet and try again.'
                : 'Could not schedule deletion. Check your internet and try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _d,
    builder: (context, _) {
      final busy = _d.busy;
      final scheduled = _d.scheduled;
      // While busy the label shows what is happening; colour follows the action.
      final String label;
      if (busy) {
        label = scheduled ? 'Cancelling deletion...' : 'Scheduling deletion...';
      } else {
        label = scheduled ? 'Cancel Account Deletion' : 'Delete Account';
      }
      final color = scheduled ? AppColors.textPrimary : AppColors.danger;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: GlassCard(
          radius: 26,
          onTap: busy ? null : _tap,
          child: SizedBox(
            height: 60,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Icon(Icons.delete_outline_rounded, size: 24, color: color),
                  const SizedBox(width: 16),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                      child: Text(
                        label,
                        key: ValueKey(label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: color),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

TextStyle get _labelStyle => TextStyle(fontSize: 16, color: AppColors.textSecondary);
TextStyle get _valueStyle => TextStyle(fontSize: 16, color: AppColors.textPrimary, fontWeight: FontWeight.w500);
TextStyle get _hintStyle => TextStyle(fontSize: 16, color: AppColors.textTertiary);

/// Solid rounded card with hairline dividers between rows.
class _SolidCard extends StatelessWidget {
  final List<Widget> children;
  const _SolidCard({required this.children});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Divider(height: 1, thickness: 1, color: AppColors.ink.withValues(alpha: 0.07)),
          ),
        );
      }
      rows.add(children[i]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: SolidCard(child: Column(children: rows)),
    );
  }
}

/// Label on the left, value (or hint) on the right; optional tap.
class _TapRow extends StatelessWidget {
  final String label;
  final String value;
  final String hint;
  final VoidCallback? onTap;
  const _TapRow({required this.label, required this.value, required this.hint, this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: Row(
        children: [
          Text(label, style: _labelStyle),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value.isEmpty ? hint : value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: value.isEmpty ? _hintStyle : _valueStyle,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Inline editable row: label on the left, right-aligned text field.
/// Saves shortly after typing stops and when the field loses focus.
class _Field extends StatefulWidget {
  final String label;
  final String value;
  final String hint;
  final int maxLines;
  final TextInputType? keyboard;
  final TextCapitalization capitalization;
  final List<TextInputFormatter>? formatters;
  final Future<void> Function(String) onSave;
  final bool compact;

  const _Field({
    required this.label,
    required this.value,
    required this.hint,
    required this.onSave,
    this.maxLines = 1,
    this.keyboard,
    this.capitalization = TextCapitalization.none,
    this.formatters,
    this.compact = false,
  });

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  late final _c = TextEditingController(text: widget.value);
  final _focus = FocusNode();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _saveNow();
    });
  }

  @override
  void didUpdateWidget(_Field old) {
    super.didUpdateWidget(old);
    // Outside change (e.g. first load) while the user is not typing here.
    if (!_focus.hasFocus && widget.value != _c.text) _c.text = widget.value;
  }

  void _saveNow() {
    _debounce?.cancel();
    if (_c.text.trim() != widget.value.trim()) unawaited(widget.onSave(_c.text));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (_c.text.trim() != widget.value.trim()) unawaited(widget.onSave(_c.text));
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: _c,
      focusNode: _focus,
      textAlign: TextAlign.end,
      minLines: 1,
      maxLines: widget.maxLines,
      keyboardType: widget.maxLines > 1 ? TextInputType.multiline : widget.keyboard,
      textInputAction: widget.maxLines > 1 ? TextInputAction.newline : TextInputAction.done,
      textCapitalization: widget.capitalization,
      inputFormatters: widget.formatters,
      style: _valueStyle,
      cursorColor: AppColors.textPrimary,
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        contentPadding: EdgeInsets.zero,
        hintText: widget.hint,
        hintStyle: _hintStyle,
      ),
      onChanged: (_) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 700), _saveNow);
      },
      onSubmitted: (_) => _saveNow(),
    );
    if (widget.compact) return field;
    return InkWell(
      onTap: () => _focus.requestFocus(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Row(
          crossAxisAlignment: widget.maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
          children: [
            Text(widget.label, style: _labelStyle),
            const SizedBox(width: 16),
            Expanded(child: field),
          ],
        ),
      ),
    );
  }
}

/// Phone: country code button + number.
class _PhoneRow extends StatelessWidget {
  final String dialCode;
  final String phone;
  final VoidCallback onPickCode;
  final Future<void> Function(String) onSave;
  const _PhoneRow({required this.dialCode, required this.phone, required this.onPickCode, required this.onSave});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
    child: Row(
      children: [
        Text('Phone', style: _labelStyle),
        const SizedBox(width: 12),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onPickCode,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(dialCode, style: _valueStyle),
                Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: AppColors.textTertiary),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _Field(
            label: 'Phone',
            value: phone,
            hint: '300 1234567',
            keyboard: TextInputType.phone,
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')), LengthLimitingTextInputFormatter(16)],
            onSave: onSave,
            compact: true,
          ),
        ),
      ],
    ),
  );
}

/// Work: job title and company, stacked on the right.
class _WorkRow extends StatelessWidget {
  final String title;
  final String company;
  final Future<void> Function(String) onTitle;
  final Future<void> Function(String) onCompany;
  const _WorkRow({required this.title, required this.company, required this.onTitle, required this.onCompany});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    child: Row(
      children: [
        Text('Work', style: _labelStyle),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            children: [
              _Field(
                label: 'Job title',
                value: title,
                hint: 'Job Title',
                capitalization: TextCapitalization.words,
                onSave: onTitle,
                compact: true,
              ),
              const SizedBox(height: 14),
              _Field(
                label: 'Company',
                value: company,
                hint: 'Company Name',
                capitalization: TextCapitalization.words,
                onSave: onCompany,
                compact: true,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Flag, country, dial code. Pakistan first.
const _countries = <(String, String, String)>[
  ('🇵🇰', 'Pakistan', '+92'),
  ('🇮🇳', 'India', '+91'),
  ('🇦🇪', 'United Arab Emirates', '+971'),
  ('🇸🇦', 'Saudi Arabia', '+966'),
  ('🇶🇦', 'Qatar', '+974'),
  ('🇴🇲', 'Oman', '+968'),
  ('🇰🇼', 'Kuwait', '+965'),
  ('🇧🇭', 'Bahrain', '+973'),
  ('🇬🇧', 'United Kingdom', '+44'),
  ('🇺🇸', 'United States / Canada', '+1'),
  ('🇦🇺', 'Australia', '+61'),
  ('🇩🇪', 'Germany', '+49'),
  ('🇫🇷', 'France', '+33'),
  ('🇮🇹', 'Italy', '+39'),
  ('🇪🇸', 'Spain', '+34'),
  ('🇹🇷', 'Turkey', '+90'),
  ('🇨🇳', 'China', '+86'),
  ('🇯🇵', 'Japan', '+81'),
  ('🇲🇾', 'Malaysia', '+60'),
  ('🇧🇩', 'Bangladesh', '+880'),
  ('🇦🇫', 'Afghanistan', '+93'),
];
