import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import '../studio_api.dart';
import 'draft.dart';

// Old workspaces have no edit timestamp. Keep their saved order for ties.
int restoredEditTime(Json page, WorkCatalog catalog, Set<String> sampleImages) {
  if (page['editedAt'] case final int time) return time;
  final tool = catalog.tool(page['toolId']);
  final defaults = WorkDraft(tool);
  final files = (page['files'] as Map? ?? {}).values.whereType<List>().expand(
    (ids) => ids,
  );
  if ((page['jobs'] as List? ?? []).isNotEmpty ||
      page['pending'] != null ||
      [
        ...files,
        page['original'],
        page['swatch'],
      ].any((id) => id != null && !sampleImages.contains(id)))
    return 1;
  final parameters = page['parameters'] as Map? ?? {};
  final title = WorkDraft.restoredTitle(tool['name'], page['title']);
  if (page['recipe'] == 'patch' &&
      title == '针织开衫改款' &&
      parameters['inputText'] == catalog.recipes['patch']?['note'])
    return 0;
  final standardTitle = title.replaceFirst(RegExp(r' [0-9]+$'), '');
  return standardTitle != defaults.title ||
          (page['mode'] ?? defaults.mode) != defaults.mode ||
          (page['selections'] as List? ?? []).isNotEmpty ||
          parameters.entries.any((e) => e.value != defaults.params[e.key])
      ? 1
      : 0;
}

// Older clients saved the guest demonstration along with real account pages.
bool isUneditedStarterPage(WorkDraft page, WorkCatalog catalog) {
  if (page.toolId != 'elements' ||
      page.title != '针织开衫改款' ||
      page.recipe != 'patch' ||
      page.editedAt != 0 ||
      page.pinned ||
      page.original != null ||
      page.swatch != null)
    return false;
  final recipe = catalog.recipes['patch'];
  if (recipe == null) return false;
  final defaults = WorkDraft(page.tool);
  if (page.mode != defaults.mode) return false;
  final expected = {...defaults.params, defaults.noteKey: recipe['note']};
  for (final entry in page.params.entries) {
    if (entry.key == '_personal' &&
        entry.value is Map &&
        (entry.value as Map).isEmpty)
      continue;
    if (!expected.containsKey(entry.key) || expected[entry.key] != entry.value)
      return false;
  }
  final base = page.files[page.primaryRole]?.singleOrNull;
  final ref = page.files['elementReferenceImage']?.singleOrNull;
  if (page.files.length != 2 ||
      base?.assetKey != 'base' ||
      base?.name != '米白针织开衫' ||
      base?.description != '' ||
      ref?.assetKey != recipe['ref'] ||
      ref?.name != recipe['refname'] ||
      ref?.description != recipe['refname'])
    return false;
  final boxes = recipe['boxes'] as List;
  if (boxes.length != page.selections.length) return false;
  for (final (i, selection) in page.selections.indexed) {
    final b = boxes[i];
    if (selection.reference != null ||
        selection.note != recipe['note'] ||
        selection.box != ui.Rect.fromLTWH(b[0], b[1], b[2], b[3]))
      return false;
  }
  return true;
}

/// Server representation. Only references and form values enter the JSON document.
class WorkspaceSnapshot {
  final Json draft;
  final Map<String, WorkImage> images;
  WorkspaceSnapshot(this.draft, this.images);
  factory WorkspaceSnapshot.capture(
    List<WorkDraft> pages,
    int current,
    Map<String, List<Json>> jobs,
    Map<String, PendingSubmission> pending, {
    int? jobLimit,
  }) {
    final images = <String, WorkImage>{};
    String remember(WorkImage image) {
      images[image.id] = image;
      return image.id;
    }

    final workspace = {
      'version': 1,
      'current': current,
      'pages': [
        for (final w in pages)
          {
            'id': w.id,
            'toolId': w.toolId,
            'mode': w.mode,
            'title': w.title,
            'editedAt': w.editedAt,
            if (w.pinned) 'pinned': true,
            'imageNotes': {
              for (final images in w.files.values)
                for (final i in images) i.id: i.description,
            },
            'parameters': {
              for (final entry in w.params.entries)
                if (entry.key != 'detailReferences' ||
                    (w.files['detailReferences'] ?? []).isNotEmpty)
                  entry.key: entry.value,
            },
            'recipe': w.recipe,
            'files': {
              for (final e in w.files.entries)
                e.key: [for (final i in e.value) remember(i)],
            },
            'selections': [
              for (final s in w.selections)
                {
                  ...s.json,
                  if (s.reference != null)
                    'referenceImageId': remember(s.reference!),
                },
            ],
            if (w.swatch != null) 'swatch': remember(w.swatch!),
            if (w.original != null) 'original': remember(w.original!),
            'jobs': [
              for (final j in (jobs[w.id] ?? <Json>[]).take(
                jobLimit ?? (jobs[w.id]?.length ?? 0),
              ))
                {
                  'id': j['id'],
                  if (j['quoteId'] != null) 'quoteId': j['quoteId'],
                  if (j['viewedStatus'] != null)
                    'viewedStatus': j['viewedStatus'],
                  if (j['spec'] != null) 'spec': j['spec'],
                  if (j['productionBaseline'] != null)
                    'productionBaseline': j['productionBaseline'],
                  if (j['overrideToken'] != null)
                    'overrideToken': j['overrideToken'],
                  if (j['origin'] != null) 'origin': j['origin'],
                  if (j['files'] != null)
                    'files': [
                      for (final im
                          in (j['files'] as Map<String, WorkImage>).values)
                        remember(im),
                    ],
                  if (j['before'] != null) 'before': remember(j['before']),
                },
            ],
            if (pending[w.id] case final p?)
              'pending': {
                'spec': p.spec,
                'quote': p.quote,
                'jobId': p.jobId,
                if (p.productionBaseline != null)
                  'productionBaseline': p.productionBaseline,
                if (p.overrideToken != null) 'overrideToken': p.overrideToken,
                'files': [for (final im in p.files.values) remember(im)],
              },
          },
      ],
      'images': [
        for (final i in images.values)
          {
            'id': i.id,
            'name': i.name,
            'mime': i.mime,
            'description': i.description,
            if (i.assetKey != null)
              'asset': i.assetKey
            else if (i.galleryId != null)
              'galleryId': i.galleryId
            else
              'digest': i.digest,
          },
      ],
    };
    return WorkspaceSnapshot(workspace, images);
  }
  Future<void> uploadNewInputs(
    StudioApi api,
    Set<String> known, {
    Future<Uint8List?> Function(String)? readDeviceImage,
    bool Function()? isCurrent,
  }) async {
    for (final i in images.values) {
      if (isCurrent?.call() == false) return;
      if (i.assetKey != null || i.galleryId != null || known.contains(i.digest))
        continue;
      final bytes = i.loaded
          ? i.file.bytes
          : await readDeviceImage?.call(i.digest);
      if (bytes == null) continue;
      if (!i.loaded && sha256.convert(bytes).toString() != i.digest)
        throw const FormatException('本机暂存的原图不完整，请重新选择');
      if (isCurrent?.call() == false) return;
      await api.putBytes('/workspace/files/${i.digest}', bytes, mime: i.mime);
      known.add(i.digest);
    }
  }
}

class RestoredWorkspace {
  final List<WorkDraft> pages = [];
  final Map<String, List<Json>> jobs = {};
  final Map<String, PendingSubmission> pending = {};
  int current = 0;
  static Future<RestoredWorkspace> read(
    Json draft,
    WorkCatalog catalog,
    StudioApi api,
    Set<String> known,
  ) async {
    final state = fromDraft(draft, catalog, api, known);
    for (final page in state.pages) {
      await loadPageImages(page, state.jobs[page.id]!, state.pending);
    }
    return state;
  }

  static RestoredWorkspace fromDraft(
    Json draft,
    WorkCatalog catalog,
    StudioApi api,
    Set<String> known, {
    Future<Uint8List?> Function(String)? readDeviceImage,
  }) {
    if (draft['version'] != 1) throw const FormatException('工作页版本不兼容');
    final state = RestoredWorkspace(), images = <String, WorkImage>{};
    for (final d in records(draft['images'])) {
      final String id = d['id'], name = d['name'];
      final String mime = d['asset'] != null ? 'image/webp' : d['mime'];
      final String? asset = d['asset'],
          gallery = d['galleryId'],
          digest = d['digest'];
      if (asset == null &&
          (gallery != null
              ? !RegExp(r'^[a-f0-9-]{36}$').hasMatch(gallery)
              : digest == null ||
                    !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest))) {
        throw const FormatException('图片引用无效');
      }
      images[id] = WorkImage.stored(
        id: id,
        name: name,
        mime: mime,
        assetKey: asset,
        galleryId: gallery,
        digest: asset == null && gallery == null ? digest : null,
        load: () async {
          if (asset != null) return WorkImage.sample(asset, name, id: id);
          if (gallery == null && readDeviceImage != null) {
            try {
              final local = await readDeviceImage(digest!);
              if (local != null && sha256.convert(local).toString() == digest)
                return await WorkImage.read(PickedFileData(name, local, mime), id: id);
            } catch (_) {
              // An unavailable device cache can still recover from the server.
            }
          }
          final Uint8List bytes;
          try {
            bytes = await api.bytes(
              gallery == null
                  ? '/workspace/files/$digest'
                  : '/gallery/$gallery/content',
            );
          } on ApiFailure catch (e) {
            if (e.status == 404 || e.status == 410) return null;
            rethrow;
          }
          final image = await WorkImage.read(
            PickedFileData(name, bytes, mime, galleryId: gallery),
            id: id,
          );
          if (gallery == null) {
            if (image.digest != digest)
              throw const FormatException('工作页图片校验失败');
            known.add(image.digest);
          }
          return image;
        },
      )..description = d['description'] ?? '';
    }
    final sampleImages = images.values
        .where((im) => im.assetKey != null)
        .map((im) => im.id)
        .toSet();
    final savedPages = records(draft['pages']);
    final originalIndex = savedPages.isEmpty
        ? 0
        : (draft['current'] as int).clamp(0, savedPages.length - 1);
    for (final (index, d) in savedPages.indexed) {
      if (d['closed'] == true) continue;
      final w = WorkDraft(catalog.tool(d['toolId']), id: d['id']);
      w.editedAt = restoredEditTime(d, catalog, sampleImages);
      w.mode = d['mode'];
      w.title = WorkDraft.restoredTitle(w.tool['name'], d['title']);
      w.pinned = d['pinned'] == true;
      final notes = d['imageNotes'] as Map? ?? {};
      final pageImages = <String, WorkImage>{};
      WorkImage? local(dynamic id) {
        final image = images[id];
        if (image == null) return null;
        return pageImages.putIfAbsent(
          image.id,
          () =>
              WorkImage.withDescription(image, notes[id] ?? image.description),
        );
      }

      w.recipe = d['recipe'];
      w.restoreParameters(d['parameters']);
      w.selectRedesignMode(catalog, w.mode);
      w.swatch = local(d['swatch']);
      w.original = local(d['original']);
      for (final e in (d['files'] as Json).entries) {
        w.files[e.key] = [for (final id in e.value) local(id)!];
      }
      if (w.toolId == 'pattern-transfer' &&
          w.params['_styleSourceChosen'] != true &&
          w.files['styleReference']?.isNotEmpty == true) {
        w.params['style'] = '跟随风格参考图';
      }
      if (w.usesSketchGarment &&
          d['parameters']['_unifiedSketch'] != true &&
          (w.files['model'] ?? []).isNotEmpty) {
        w.params['presentation'] = '模特上身 · 正面';
      }
      w.selections = [
        for (final s in records(d['selections']))
          Selection(
            ui.Rect.fromLTWH(
              (s['x'] as num).toDouble(),
              (s['y'] as num).toDouble(),
              (s['width'] as num).toDouble(),
              (s['height'] as num).toDouble(),
            ),
            s['note'],
            id: s['id'],
            reference: local(s['referenceImageId']),
          ),
      ];
      if ((d['jobs'] as List? ?? []).isEmpty &&
          d['pending'] == null &&
          isUneditedStarterPage(w, catalog))
        continue;
      if (index < originalIndex) state.current++;
      state.jobs[w.id] = [
        for (final j in records(d['jobs']))
          {
            'id': j['id'],
            if (j['quoteId'] != null) 'quoteId': j['quoteId'],
            'spec': j['spec'],
            'origin': j['origin'],
            'overrideToken': j['overrideToken'],
            'productionBaseline': j['productionBaseline'],
            'files': <String, WorkImage>{
              for (final id in (j['files'] ?? [])) id: images[id]!,
              for (final id in (j['files'] ?? []))
                if (images[id]?.galleryId != null)
                  images[id]!.galleryId!: images[id]!,
            },
            'viewedStatus': j['viewedStatus'],
            'status': 'queued',
            'items': [],
            'before': images[j['before']],
          },
      ];
      final p = d['pending'];
      if (p != null) {
        state.pending[w.id] =
            PendingSubmission(p['spec'], p['quote'], {
                for (final id in p['files']) id: images[id]!,
                for (final id in p['files'])
                  if (images[id]?.galleryId != null)
                    images[id]!.galleryId!: images[id]!,
              })
              ..jobId = p['jobId']
              ..overrideToken = p['overrideToken']
              ..productionBaseline = p['productionBaseline'];
      }
      state.pages.add(w);
    }
    if (state.pages.isNotEmpty && state.current >= state.pages.length) {
      state.current = state.pages.length - 1;
    }
    return state;
  }
}

/// Resolve only this page's references. A deleted gallery image invalidates its
/// regions and unsubmitted intent, as in a full workspace restore.
Future<void> loadPageImages(
  WorkDraft page,
  List<Json> jobs,
  Map<String, PendingSubmission> pending,
) async {
  final intent = pending[page.id];
  final images = <WorkImage>{
    ...page.files.values.expand((files) => files),
    if (page.original case final image?) image,
    if (page.swatch case final image?) image,
    ...page.selections.map((box) => box.reference).whereType<WorkImage>(),
    for (final job in jobs) ...[
      if (job['before'] case final WorkImage image) image,
      ...(job['files'] as Map<String, WorkImage>?)?.values ?? <WorkImage>[],
    ],
    ...?intent?.files.values,
  };
  final missing = <String>{};
  for (final image in images) {
    if (!image.loaded && !await image.load()) missing.add(image.id);
  }
  if (missing.isEmpty) return;
  bool removed(WorkImage? image) => missing.contains(image?.id);
  if (page.files[page.primaryRole]?.any(removed) == true)
    page.selections.clear();
  for (final files in page.files.values) {
    files.removeWhere(removed);
  }
  if (removed(page.original)) page.original = null;
  if (removed(page.swatch)) page.swatch = null;
  for (final box in page.selections) {
    if (removed(box.reference)) box.reference = null;
  }
  for (final job in jobs) {
    if (removed(job['before'])) job.remove('before');
    (job['files'] as Map<String, WorkImage>?)?.removeWhere(
      (_, im) => removed(im),
    );
  }
  if (intent != null &&
      identical(pending[page.id], intent) &&
      intent.files.values.any(removed)) {
    if (intent.jobId == null) {
      pending.remove(page.id);
    } else {
      intent.files.removeWhere((_, im) => removed(im));
    }
  }
}
