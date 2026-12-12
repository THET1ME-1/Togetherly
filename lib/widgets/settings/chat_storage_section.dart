import 'package:flutter/material.dart';

import '../../dict_strings.dart' show trKey;
import '../../services/chat/auto_download.dart';
import '../../services/locale_service.dart';
import '../../theme/profile_theme.dart';
import '../app_sheet.dart';
import '../chat/chat_haptics.dart';
import '../settings_scaffold.dart';

/// Подпись правила: «Фото, видео, файлы до 100 МБ», «Ничего, только по нажатию».
String autoRuleLabel(AutoRule r) {
  if (r.kinds.isEmpty || r.maxMb <= 0) return trKey('ca.autoNothing');
  // Слова хранятся с заглавной; в середине перечня — строчные, кроме
  // немецкого, где существительное всегда с заглавной.
  final keepCase = LocaleService.instance.language == AppLanguage.de;
  final names = [
    for (final (i, k) in [for (final k in AutoKind.values) if (r.kinds.contains(k)) k].indexed)
      i == 0 || keepCase ? trKey('ca.auto_${k.name}') : trKey('ca.auto_${k.name}').toLowerCase(),
  ];
  return trKey('ca.autoUpTo').replaceAll('{what}', names.join(', ')).replaceAll('{mb}', '${r.maxMb}');
}

String sendQualityLabel(SendQuality q) => trKey(switch (q) {
      SendQuality.auto => 'ca.qAuto',
      SendQuality.sharp => 'ca.qSharp',
      SendQuality.economy => 'ca.qEconomy',
    });

/// Чат в «Памяти телефона» — экран 10 макета: сколько держать скачанное,
/// что качать сразу по Wi-Fi, мобильной сети и в роуминге, с каким
/// качеством отправлять.
class ChatStorageSection extends StatefulWidget {
  const ChatStorageSection({super.key});

  @override
  State<ChatStorageSection> createState() => _ChatStorageSectionState();
}

class _ChatStorageSectionState extends State<ChatStorageSection> {
  AutoDownloadPrefs _p = AutoDownloadPrefs.defaults;

  @override
  void initState() {
    super.initState();
    AutoDownloadPrefs.load().then((p) {
      if (mounted) setState(() => _p = p);
    });
  }

  Future<void> _set(AutoDownloadPrefs p) async {
    setState(() => _p = p);
    await p.save();
  }

  Future<void> _editRule(ChatNet net, String title) async {
    final r = await showAppSheet<AutoRule>(
      context,
      builder: (ctx) => SheetScaffold(title: title, child: _RuleEditor(rule: _p.ruleFor(net))),
    );
    if (r == null) return;
    await _set(switch (net) {
      ChatNet.wifi => _p.copyWith(wifi: r),
      ChatNet.mobile => _p.copyWith(mobile: r),
      _ => _p.copyWith(roaming: r),
    });
  }

  Future<void> _editQuality() async {
    final q = await showAppSheet<SendQuality>(
      context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return SheetScaffold(
          title: trKey('ca.quality'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final q in SendQuality.values)
                ListTile(
                  leading: Icon(
                    q == _p.quality ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    color: cs.primary,
                  ),
                  title: Text(sendQualityLabel(q)),
                  onTap: () {
                    ChatHaptics.tap();
                    Navigator.of(ctx).pop(q);
                  },
                ),
            ],
          ),
        );
      },
    );
    if (q != null) await _set(_p.copyWith(quality: q));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(trKey('ca.keepTitle')),
        Row(
          children: [
            for (final (i, k) in KeepFor.values.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Material(
                  color: k == _p.keep ? cs.primary : cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      ChatHaptics.tap();
                      _set(_p.copyWith(keep: k));
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          trKey('ca.keep_${k.name}'),
                          style: TextStyle(
                            fontFamily: ProfileTheme.bodyFont,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: k == _p.keep ? cs.onPrimary : cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        SettingsSection(trKey('ca.autoTitle')),
        SettingsGroup([
          for (final (net, icon, key) in [
            (ChatNet.wifi, Icons.wifi_rounded, 'ca.netWifi'),
            (ChatNet.mobile, Icons.signal_cellular_alt_rounded, 'ca.netMobile'),
            (ChatNet.roaming, Icons.flight_rounded, 'ca.netRoaming'),
          ])
            SettingsRow(
              icon: icon,
              title: trKey(key),
              subtitle: autoRuleLabel(_p.ruleFor(net)),
              trailing: const SettingsChevron(),
              onTap: () => _editRule(net, trKey(key)),
            ),
        ]),
        SettingsSection(trKey('ca.sendTitle')),
        SettingsGroup([
          SettingsRow(
            icon: Icons.hd_rounded,
            title: trKey('ca.quality'),
            subtitle: sendQualityLabel(_p.quality),
            trailing: const SettingsChevron(),
            onTap: _editQuality,
          ),
        ]),
      ],
    );
  }
}

class _RuleEditor extends StatefulWidget {
  const _RuleEditor({required this.rule});
  final AutoRule rule;

  @override
  State<_RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<_RuleEditor> {
  static const _limits = [5, 15, 50, 100, 200];
  late final Set<AutoKind> _kinds = {...widget.rule.kinds};
  late int _mb = widget.rule.maxMb > 0 ? widget.rule.maxMb : 15;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final k in AutoKind.values)
          SwitchListTile(
            key: ValueKey('auto-kind-${k.name}'),
            value: _kinds.contains(k),
            title: Text(trKey('ca.autoKind_${k.name}')),
            onChanged: (v) {
              ChatHaptics.tap();
              setState(() => v ? _kinds.add(k) : _kinds.remove(k));
            },
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Text(trKey('ca.autoLimit'),
              style: TextStyle(fontFamily: ProfileTheme.bodyFont, fontSize: 13, color: cs.onSurfaceVariant)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mb in _limits)
                ChoiceChip(
                  label: Text(trKey('ca.mb').replaceAll('{n}', '$mb')),
                  selected: mb == _mb,
                  onSelected: (_) {
                    ChatHaptics.tap();
                    setState(() => _mb = mb);
                  },
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(AutoRule(kinds: _kinds, maxMb: _mb)),
            child: Text(trKey('ca.done')),
          ),
        ),
      ],
    );
  }
}
