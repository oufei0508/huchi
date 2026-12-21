import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_state.dart';
import '../../core/models/records.dart';
import '../../core/services/validation.dart';
import '../../widgets/common.dart';
import 'ai_provider.dart';
import 'food_draft.dart';

/// 「記到今天」 from a chat answer. The same source the chat uses lists the
/// foods of that answer once; nothing is written until 「確認寫入」. Pops with
/// a short message when entries were written.
class ChatRecordPage extends StatefulWidget {
  const ChatRecordPage({
    super.key,
    required this.provider,
    required this.model,
    required this.sourceLabel,
    required this.question,
    required this.answer,
  });

  final AiProvider provider;
  final String model;
  final String sourceLabel;
  final String question;
  final String answer;

  /// What the model is asked to list. The numbers must stay the ones the
  /// user just read in the chat.
  static String description(String question, String answer) {
    String cut(String s, int max) => s.length > max ? '${s.substring(0, max)}…（略）' : s;
    return '以下是一段聊天的問與答。請把「答」裡估算過的食物逐項列出，數值以「答」寫的為準，'
        '寫範圍時取中間值，沒寫到的營養素再自行估算；合計不要另列一項。'
        '「答」只是建議、沒有具體食物時 items 用空陣列。\n'
        '問：${cut(question, 500)}\n答：${cut(answer, 3000)}';
  }

  @override
  State<ChatRecordPage> createState() => _ChatRecordPageState();
}

class _ChatRecordPageState extends State<ChatRecordPage> {
  List<FoodEstimate>? _items;
  String _notes = '';
  AiAnalysis? _record;
  MealType? _meal;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final state = context.read<AppState>();
    final provider = widget.provider;
    try {
      final result = await provider.analyzeFood(
        model: widget.model,
        description: ChatRecordPage.description(widget.question, widget.answer),
      );
      if (!mounted) return; // Closed while waiting: nothing to keep.
      final record = await state.recordAnalysis(
        kind: AiKind.foodText,
        provider: provider.id,
        model: provider.lastModelUsed ?? (widget.model.isEmpty ? 'default' : widget.model),
        inputText: '聊天：${widget.question}',
        resultJson: jsonEncode({
          'items': [for (final i in result.items) i.toJson()],
          'notes': result.notes,
        }),
      );
      if (!mounted) {
        await state.resolveAnalysis(record, AiStatus.discarded);
        return;
      }
      setState(() {
        _items = result.items;
        _notes = result.notes;
        _record = record;
      });
    } on NoFoodFound catch (e) {
      // General advice has nothing to record; that is an answer, not a fault.
      if (mounted) {
        setState(() {
          _items = [];
          _notes = e.notes;
        });
      }
    } on AiException catch (e) {
      if (mounted) setState(() => _error = '${widget.sourceLabel}：${e.message}');
    } catch (e) {
      if (mounted) setState(() => _error = '發生錯誤：$e');
    }
  }

  void _retry() {
    setState(() => _error = null);
    _read();
  }

  Future<void> _save() async {
    final items = _items, record = _record;
    if (_saving || items == null || items.isEmpty || record == null) return;
    setState(() => _saving = true);
    final state = context.read<AppState>();
    final day = state.today;
    final meal = _meal ?? MealType.forHour(state.clock.local(state.defaultInstant(day)).hour);
    try {
      await saveFoodDraft(state, items: items, record: record, day: day, meal: meal);
      _record = null; // Settled: leaving must not mark it as discarded.
      if (mounted) Navigator.pop(context, '已寫入 ${items.length} 筆到今天的${meal.label}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, '儲存失敗：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final items = _items;
    final total = items?.fold(0.0, (sum, i) => sum + i.calories) ?? 0;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        final record = _record;
        if (didPop && record != null) {
          context.read<AppState>().resolveAnalysis(record, AiStatus.discarded);
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('記到今天')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (_error != null) ...[
              Text(_error!, style: TextStyle(color: t.colorScheme.error)),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重試'),
                ),
              ),
            ] else if (items == null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text('正在把回答整理成清單…（${widget.sourceLabel}）', textAlign: TextAlign.center),
                  ],
                ),
              )
            else if (items.isEmpty)
              EmptyHint(
                icon: Icons.ramen_dining_outlined,
                text: '這則回答沒有可以記錄的食物。${_notes.isEmpty ? '' : '\n$_notes'}',
              )
            else ...[
              FoodDraftEditor(
                items: items,
                notes: _notes,
                meal: _meal,
                onMeal: (v) => setState(() => _meal = v),
                onChanged: () => setState(() {}),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Text('確認寫入 ${items.length} 項・${fmt(total, digits: 0)} kcal'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
