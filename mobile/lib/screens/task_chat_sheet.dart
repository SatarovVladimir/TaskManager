import 'dart:async';

import 'package:flutter/material.dart';

import '../models/workspace_models.dart';
import '../services/api_service.dart';

class TaskChatSheet extends StatefulWidget {
  const TaskChatSheet({
    super.key,
    required this.api,
    required this.task,
    required this.currentUser,
  });

  final ApiService api;
  final WorkTask task;
  final AppUser currentUser;

  @override
  State<TaskChatSheet> createState() => _TaskChatSheetState();
}

class _TaskChatSheetState extends State<TaskChatSheet> {
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  List<TaskMessage> _messages = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _refreshTimer = Timer.periodic(
        const Duration(seconds: 5), (_) => _loadMessages(silent: true));
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
        heightFactor: 0.76,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Container(
              decoration: const BoxDecoration(
                color: Color(0xFFF3F6F1),
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              ),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                  child: Row(children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE6F0E7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.chat_bubble_outline,
                          color: Color(0xFF24543F), size: 19),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.task.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          const Text('Чат задачи',
                              style: TextStyle(
                                  color: Color(0xFF68756E), fontSize: 12)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Обновить сообщения',
                      onPressed: _loading ? null : _loadMessages,
                      icon: const Icon(Icons.refresh),
                    ),
                    IconButton(
                      tooltip: 'Закрыть чат',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ]),
                ),
                const Divider(height: 1),
                Expanded(child: _messageList()),
                const Divider(height: 1),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      14, 11, 12, 11 + MediaQuery.viewInsetsOf(context).bottom),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('task-chat-input'),
                            controller: _messageController,
                            minLines: 1,
                            maxLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              hintText: 'Написать сообщение',
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                            ),
                            onSubmitted: (_) => _sendMessage(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          key: const Key('task-chat-send'),
                          tooltip: 'Отправить сообщение',
                          onPressed: _sending ? null : _sendMessage,
                          icon: _sending
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send_rounded),
                        ),
                      ]),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _messageList() {
    if (_loading && _messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, textAlign: TextAlign.center),
            TextButton(
                onPressed: _loadMessages, child: const Text('Повторить')),
          ]),
        ),
      );
    }
    if (_messages.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Сообщений пока нет. Обсудите задачу здесь.'),
        ),
      );
    }
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final message = _messages[index];
        final own = message.senderId == widget.currentUser.userId;
        return Align(
          alignment: own ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
            decoration: BoxDecoration(
              color: own ? const Color(0xFFE0F0E4) : Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFDCE4DC)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!own)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(message.senderName,
                        style: const TextStyle(
                            color: Color(0xFF24543F),
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                Text(message.body),
                const SizedBox(height: 3),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(_messageTime(message.createdAt),
                      style: const TextStyle(
                          color: Color(0xFF7B867F), fontSize: 10)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _loadMessages({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final messages = await widget.api.taskMessages(widget.task.id);
      if (!mounted) return;
      final changed = messages.length != _messages.length ||
          (messages.isNotEmpty &&
              (_messages.isEmpty || messages.last.id != _messages.last.id));
      setState(() {
        _messages = messages;
        _loading = false;
        _error = null;
      });
      if (changed) _scrollToEnd();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Не удалось загрузить сообщения';
        });
      }
    }
  }

  Future<void> _sendMessage() async {
    final body = _messageController.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.sendTaskMessage(widget.task.id, body);
      _messageController.clear();
      await _loadMessages(silent: true);
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }
}

String _messageTime(DateTime value) {
  final local = value.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}
