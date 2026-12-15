import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../widgets/glass_components.dart';
import '../widgets/native_ui.dart';
import '../widgets/study_ui.dart';
import 'native_tools.dart';
import 'protected_paper_reader.dart';

class ExamShop extends StatefulWidget {
  const ExamShop(
      {super.key,
      required this.api,
      required this.signedIn,
      required this.onSignIn,
      required this.onWallet});
  final ApiClient api;
  final bool signedIn;
  final Future<bool> Function() onSignIn;
  final VoidCallback onWallet;
  @override
  State<ExamShop> createState() => _ExamShopState();
}

class _ExamShopState extends State<ExamShop> {
  final controller = TextEditingController();
  final selected = <int>{};
  final _owned = <int, Map<String, dynamic>>{};
  final _checked = <int>{};
  List<Map<String, dynamic>> rows = [];
  Map<String, dynamic>? quote;
  Object? error, paymentError;
  bool loading = false, paying = false, more = false, confirming = false;
  late bool signedIn = widget.signedIn;
  String query = '';
  int page = 1, revision = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> load({bool next = false, String? term}) async {
    if (paying || (next && loading)) return;
    final token = ++revision;
    final target = (term ?? query).trim();
    final requested = next ? page + 1 : 1;
    setState(() {
      loading = true;
      error = null;
      if (query != target) {
        rows = [];
        more = false;
      }
      query = target;
    });
    try {
      final data = unpack(await widget.api.getJson(
        '/exam-summaries?q=${Uri.encodeQueryComponent(query)}&page=$requested',
      ));
      if (!mounted || revision != token) return;
      final items = records(data['items']);
      setState(() {
        rows = next ? [...rows, ...items] : items;
        page = requested;
        more = data['has_more'] == true;
      });
      if (signedIn) await _checkOwnership(items.map((row) => row['id']).whereType<int>(), token);
    } catch (e) {
      if (mounted && revision == token) setState(() => error = e);
    } finally {
      if (mounted && revision == token) setState(() => loading = false);
    }
  }

  Future<void> _checkOwnership(Iterable<int> input, int token) async {
    final ids = input.toSet();
    if (ids.isEmpty) return;
    final session = widget.api.sessionGeneration;
    final data = unpack(await widget.api.getJson('/exam-summaries/ownership?ids=${ids.join(',')}'));
    if (!mounted || revision != token || session != widget.api.sessionGeneration) return;
    setState(() {
      _checked.addAll(ids);
      _owned.removeWhere((id, _) => ids.contains(id));
      for (final item in records(data['items'])) {
        if (item['file_id'] case final int id when ids.contains(id)) {
          _owned[id] = item;
          if (selected.remove(id)) quote = null;
        }
      }
    });
  }

  Future<void> _alreadyPurchased(Map<String, dynamic> item, String title) async {
    final session = widget.api.sessionGeneration;
    final read = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Already purchased'),
        content: Text('You already purchased $title. It is in My Exam Summaries.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Read now')),
        ],
      ),
    );
    if (mounted && read == true && session == widget.api.sessionGeneration) {
      await _openSummary(context, widget.api, item);
    }
  }

  Future<bool> signIn() async {
    final ok = await widget.onSignIn();
    if (!mounted || !ok) return false;
    setState(() {
      signedIn = true;
      paymentError = null;
      quote = null;
    });
    return true;
  }

  Future<void> checkout() async {
    if (paying || selected.isEmpty) return;
    setState(() {
      paying = true;
      paymentError = null;
    });
    var reload = false;
    try {
      if (!signedIn) {
        if (!await signIn()) return;
        reload = true;
      }
      if (!mounted) return;
      final session = widget.api.sessionGeneration;
      await _checkOwnership(selected, revision);
      if (!mounted || session != widget.api.sessionGeneration) return;
      if (selected.isEmpty) {
        nuMessage(context, 'The selected summaries are already in your PDF bookshelf.');
        reload = true;
        return;
      }
      setState(() => confirming = true);
      final approved = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (context) => _ExamWalletReview(
          load: () async {
            final data = quote ?? unpack(await widget.api.postJson(
              '/exam-summaries/quote',
              {'file_ids': selected.toList()},
            ));
            final id = data['quote_id'];
            if (id is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
              throw const ApiException('The order total could not be confirmed.');
            }
            return data;
          },
        ),
      );
      if (mounted) setState(() => confirming = false);
      if (approved == null || !mounted || session != widget.api.sessionGeneration) {
        return;
      }
      final id = approved['quote_id'] as String;
      quote = approved;
      final order = unpack(await widget.api.postJson(
          '/exam-summaries/purchase', {'quote_id': id},
          idempotencyKey: 'app-$id'));
      if (!mounted || session != widget.api.sessionGeneration) return;
      setState(() {
        quote = null;
        selected.clear();
        for (final item in records(order['items'])) {
          if (item['file_id'] case final int id) _owned[id] = item;
        }
      });
      reload = true;
      await pushNu(context, OrderPage(api: widget.api, id: '${order['id']}'));
    } catch (e) {
      if (mounted) {
        nuMessage(context, e is ApiException ? e.message : 'Check My Exam Summaries before retrying the payment.');
        reload = reload || e is ApiException && e.code == 'ALREADY_OWNED';
        setState(() {
          paymentError = e;
          if (e is ApiException &&
              [
                'QUOTE_EXPIRED',
                'PRICE_CHANGED',
                'FILE_UNAVAILABLE',
                'SUMMARY_MASTER_REFERENCE',
                'SUMMARY_MASTER_MISSING',
                'ALREADY_OWNED',
                'LOGIN_REQUIRED'
              ].contains(e.code)) {
            quote = null;
          }
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          paying = false;
          confirming = false;
        });
        if (reload) await load();
      }
    }
  }

  @override
  Widget build(BuildContext context) => NuPage(
        title: 'Exam Summary',
        actions: [
          IconButton(
              tooltip: 'My Exam Summaries',
              icon: const Icon(Icons.shopping_cart_outlined),
              onPressed: paying
                  ? null
                  : () async {
                      if ((signedIn || await signIn()) && context.mounted) {
                        await pushNu(context, OrdersPage(api: widget.api));
                        if (mounted) await load();
                      }
                    }),
        ],
        child: Column(children: [
          Expanded(
              child: RefreshIndicator(
                  onRefresh: load,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                          padding: const EdgeInsets.fromLTRB(13, 12, 13, 8),
                          sliver: SliverList.list(children: [
                            const GlassHero(
                                title: 'Revise with focus',
                                subtitle:
                                    'Browse exam revision PDFs and keep purchases in your account.',
                                icon: Icons.layers_rounded),
                            const SizedBox(height: 11),
                            StudySearch(
                                controller: controller,
                                hint: 'Search a course or exam summary',
                                onSubmit: (value) => load(term: value)),
                            NuTitle(
                                query.isEmpty
                                    ? 'Available summaries'
                                    : 'Search results',
                                subtitle:
                                    'Select the PDFs you want to review.'),
                            if (loading || (paying && !confirming))
                              const LinearProgressIndicator(minHeight: 2),
                            if (error != null)
                              StudyError(
                                  feature: 'Exam Summary catalogue',
                                  error: error!,
                                  retry: load),
                            if (paymentError != null) ...[
                              StudyError(
                                  feature: 'Exam Summary checkout',
                                  error: paymentError!,
                                  retry: checkout,
                                  signIn: () async {
                                    if (await signIn()) await checkout();
                                  }),
                              const SizedBox(height: 8),
                            ],
                            if (!loading && error == null && rows.isEmpty)
                              const StudyNotice(
                                  title: 'No matching summaries',
                                  message:
                                      'Try a course code or clear your search to see the available PDFs.',
                                  icon: Icons.search_off_rounded),
                          ])),
                      SliverPadding(
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                          sliver: SliverList.builder(
                            itemCount: rows.length,
                            itemBuilder: (context, index) {
                              final row = rows[index],
                                  id = int.tryParse('${rows[index]['id']}');
                              final chosen =
                                  id != null && selected.contains(id);
                              final purchased = _owned[id];
                              final name = '${row['name']}';
                              if (purchased != null) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 7),
                                  child: StudyFileRow(
                                    icon: const PdfFileBadge(),
                                    title: name,
                                    subtitle: 'Already purchased · Read in app',
                                    onTap: () => _alreadyPurchased(purchased, name),
                                  ),
                                );
                              }
                              if (signedIn && !_checked.contains(id)) {
                                return GlassSurface(
                                  child: ListTile(
                                    leading: const PdfFileBadge(),
                                    title: Text(name),
                                    subtitle: Text(loading ? 'Checking your purchases…' : 'Refresh to check your purchases'),
                                  ),
                                );
                              }
                              return Padding(
                                  padding: const EdgeInsets.only(bottom: 7),
                                  child: GlassSurface(
                                    radius: 17,
                                    highlight: chosen,
                                    child: CheckboxListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 10, vertical: 4),
                                      value: chosen,
                                      onChanged: paying || id == null
                                          ? null
                                          : (value) {
                                            if (value == true && selected.length >= 30) {
                                              nuMessage(context, 'Choose up to 30 summaries per order.');
                                              return;
                                            }
                                            setState(() {
                                                if (value == true) {
                                                  selected.add(id);
                                                } else {
                                                  selected.remove(id);
                                                }
                                                quote = null;
                                                paymentError = null;
                                            });
                                          },
                                      secondary: const PdfFileBadge(),
                                      title: Text('${row['name']}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 14)),
                                      subtitle: Text(
                                          'PDF  ·  ${naira(row['price_kobo'])}',
                                          style: TextStyle(
                                              color: nuMuted(context),
                                              fontSize: 12)),
                                    ),
                                  ));
                            },
                          )),
                      SliverToBoxAdapter(
                          child: Padding(
                              padding: const EdgeInsets.fromLTRB(13, 5, 13, 18),
                              child: more
                                  ? GlassAction(
                                      label: 'Load more summaries',
                                      onPressed: loading || paying
                                          ? null
                                          : () => load(next: true))
                                  : null)),
                    ],
                  ))),
          Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: GlassSurface(
                radius: 19,
                padding: const EdgeInsets.fromLTRB(9, 9, 9, 1),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlassAction(
                          label: paying
                              ? 'Working…'
                              : selected.isEmpty
                                  ? 'Select a summary'
                                  : signedIn
                                      ? 'Review ${selected.length} selected'
                                      : 'Sign in to review order',
                          icon: Icons.arrow_forward_rounded,
                          onPressed:
                              paying || selected.isEmpty ? null : checkout),
                      TextButton(
                          onPressed: paying ? null : widget.onWallet,
                          child: const Text('Open central wallet')),
                    ]),
              )),
        ]),
      );
}

class _ExamWalletReview extends StatefulWidget {
  const _ExamWalletReview({required this.load});

  final Future<Map<String, dynamic>> Function() load;

  @override
  State<_ExamWalletReview> createState() => _ExamWalletReviewState();
}

class _ExamWalletReviewState extends State<_ExamWalletReview> {
  late Future<Map<String, dynamic>> _quote = widget.load();

  @override
  Widget build(BuildContext context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(15, 0, 15, 14),
        child: FutureBuilder<Map<String, dynamic>>(
          future: _quote,
          builder: (context, snapshot) {
            final quote = snapshot.data;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const GlassHero(
                  title: 'Review your order',
                  subtitle: 'Exam Summaries  ·  Central Wallet',
                  icon: Icons.shopping_bag_outlined,
                  compact: true,
                ),
                const SizedBox(height: 10),
                if (snapshot.hasError)
                  StudyError(
                    feature: 'Exam Summary checkout',
                    error: snapshot.error!,
                    retry: () => setState(() => _quote = widget.load()),
                  )
                else if (snapshot.connectionState != ConnectionState.done || quote == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        LinearProgressIndicator(),
                        SizedBox(height: 10),
                        Text('Checking the PDFs and wallet total…'),
                      ],
                    ),
                  )
                else ...[
                  for (final item in records(quote['items']))
                    GlassRow(
                      icon: Icons.picture_as_pdf_rounded,
                      title: '${item['name']}',
                      subtitle: naira(item['price_kobo']),
                      compact: true,
                    ),
                  NuTitle(naira(quote['total_kobo']),
                    subtitle: 'Total including ${naira(quote['fee_kobo'])} service charge'),
                  GlassAction(
                    label: 'Pay from wallet',
                    icon: Icons.lock_outline,
                    onPressed: () => Navigator.pop(context, quote),
                  ),
                ],
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        ),
      ),
    );
}

class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key, required this.api});
  final ApiClient api;
  @override
  Widget build(BuildContext context) => _OrderReader(api: api);
}

class OrderPage extends StatelessWidget {
  const OrderPage({super.key, required this.api, required this.id});
  final ApiClient api;
  final String id;
  @override
  Widget build(BuildContext context) => _OrderReader(api: api, id: id);
}

class _OrderReader extends StatefulWidget {
  const _OrderReader({required this.api, this.id});
  final ApiClient api;
  final String? id;
  @override
  State<_OrderReader> createState() => _OrderReaderState();
}

class _OrderReaderState extends State<_OrderReader> {
  bool website = false;
  late Future<Map<String, dynamic>> order = load();
  Future<Map<String, dynamic>> load() => widget.api
      .getJson(website ? '/exam-summaries/website' : widget.id == null ? '/orders' : '/orders/${widget.id}')
      .then(unpack);
  void retry() => setState(() => order = load());

  void openItem(Map<String, dynamic> row) {
    if (widget.id == null && !website && row['name'] == null) {
      pushNu(context, OrderPage(api: widget.api, id: '${row['id']}'));
      return;
    }
    _openSummary(context, widget.api, row);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    return NuPage(
        title: id == null ? 'My Exam Summaries' : 'Order #$id',
        child: FutureBuilder(
          future: order,
          builder: (context, snapshot) {
            final data = snapshot.data;
            final rows = snapshot.connectionState == ConnectionState.done && data != null
                ? records(id == null && !website ? data['files'] ?? data['items'] : data['items'])
                : <Map<String, dynamic>>[];
            return ListView(
                padding: const EdgeInsets.fromLTRB(13, 12, 13, 22),
                children: [
                  GlassHero(
                      title:
                          id == null ? 'Your PDF bookshelf' : 'Ready to revise',
                      subtitle: id == null
                          ? 'PDFs purchased with this account.'
                          : 'Tap a PDF to open it in NOUN Update.',
                      icon: Icons.library_books_outlined),
                  const SizedBox(height: 12),
                  if (id == null) ...[
                    Wrap(spacing:8,children:[
                      ChoiceChip(label:const Text('App orders'),selected:!website,onSelected:(_){
                        if(website)setState(() {website=false;order=load();});
                      }),
                      ChoiceChip(label:const Text('Website purchases'),selected:website,onSelected:(_){
                        if(!website)setState(() {website=true;order=load();});
                      }),
                    ]),
                  ],
                  if (snapshot.hasError)
                    StudyError(
                        feature: 'Your purchases',
                        error: snapshot.error!,
                        retry: retry)
                  else if (!snapshot.hasData)
                    const LinearProgressIndicator(minHeight: 2)
                  else if (rows.isEmpty)
                    const StudyNotice(
                        title: 'No purchases yet',
                        message: 'Your Exam Summary orders will appear here.'),
                  for (final row in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: StudyFileRow(
                        icon: row['name'] == null
                            ? const GlassLineIcon(Icons.receipt_long_outlined)
                            : const PdfFileBadge(),
                        title: '${row['name'] ?? 'Exam Summary purchase'}',
                        subtitle: row['name'] == null
                            ? 'Order #${row['id']} · ${naira(row['total_kobo'])}'
                            : row['reader_path'] is String
                                ? 'Protected summary  ·  Read in app'
                                : 'PDF  ·  Open in reader',
                        onTap: () => openItem(row),
                      ),
                    ),
                ]);
          },
        ));
  }
}

Future<void> _openSummary(BuildContext context, ApiClient api, Map<String, dynamic> row) async {
  final title = '${row['name'] ?? 'Exam Summary'}';
  final readerPath = row['reader_path'];
  final pdfPath = row['pdf_path'] ?? (row['id'] is int ? '/downloads/${row['id']}/pdf' : null);
  if (readerPath is String) {
    await pushNu(context, ProtectedPaperReader.summary(api: api, path: readerPath, title: title));
  } else if (pdfPath is String) {
    await pushNu(context, NativePdf(api: api, path: pdfPath, title: title));
  } else {
    nuMessage(context, 'This purchase has no reader link. Check My Exam Summaries or contact support.');
  }
}
