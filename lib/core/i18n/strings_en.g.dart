///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import
// dart format off

part of 'strings.g.dart';

// Path: <root>
typedef TranslationsEn = Translations; // ignore: unused_element
class Translations with BaseTranslations<AppLocale, Translations> {
	/// Returns the current translations of the given [context].
	///
	/// Usage:
	/// final t = Translations.of(context);
	static Translations of(BuildContext context) => InheritedLocaleData.of<AppLocale, Translations>(context).translations;

	/// You can call this constructor and build your own translation instance of this locale.
	/// Constructing via the enum [AppLocale.build] is preferred.
	Translations({Map<String, Node>? overrides, PluralResolver? cardinalResolver, PluralResolver? ordinalResolver, TranslationMetadata<AppLocale, Translations>? meta})
		: assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
		  _meta = meta ?? TranslationMetadata(
		    locale: AppLocale.en,
		    overrides: overrides ?? {},
		    cardinalResolver: cardinalResolver,
		    ordinalResolver: ordinalResolver,
		  ) {
		_meta.setFlatMapFunction(_flatMapFunction);
	}

	/// Metadata for the translations of <en>.
	final TranslationMetadata<AppLocale, Translations> _meta;
	@override TranslationMetadata<AppLocale, Translations> get $meta => _meta;

	/// Access flat map
	dynamic operator[](String key) => _meta.getTranslation(key);

	late final Translations _root = this; // ignore: unused_field

	Translations $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => Translations(meta: meta ?? this.$meta);

	// Translations

	/// en: 'copi'
	String get appName => 'copi';

	late final Translations$home$en home = Translations$home$en.internal(_root);
	late final Translations$settings$en settings = Translations$settings$en.internal(_root);
	late final Translations$presets$en presets = Translations$presets$en.internal(_root);
	late final Translations$compare$en compare = Translations$compare$en.internal(_root);
	late final Translations$sync$en sync = Translations$sync$en.internal(_root);
	late final Translations$about$en about = Translations$about$en.internal(_root);
	late final Translations$logs$en logs = Translations$logs$en.internal(_root);
	late final Translations$errors$en errors = Translations$errors$en.internal(_root);
}

// Path: home
class Translations$home$en {
	Translations$home$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Copies'
	String get presets => 'Copies';

	/// en: 'Settings'
	String get settings => 'Settings';

	/// en: 'No access'
	String get noAccess => 'No access';

	/// en: 'Allow'
	String get allow => 'Allow';

	/// en: 'Empty'
	String get empty => 'Empty';

	/// en: 'Disks'
	String get disks => 'Disks';

	late final Translations$home$roots$en roots = Translations$home$roots$en.internal(_root);
}

// Path: settings
class Translations$settings$en {
	Translations$settings$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Settings'
	String get title => 'Settings';

	/// en: 'Accent'
	String get accent => 'Accent';

	/// en: 'Language'
	String get language => 'Language';

	/// en: 'Files and logs'
	String get files => 'Files and logs';

	/// en: 'Show hidden files'
	String get showHidden => 'Show hidden files';

	/// en: 'Hide paths in log files'
	String get hideLogPaths => 'Hide paths in log files';

	/// en: 'Русский'
	String get russian => 'Русский';

	/// en: 'English'
	String get english => 'English';

	/// en: 'Folders'
	String get permissions => 'Folders';

	/// en: 'Version'
	String get version => 'Version';

	/// en: 'Logs'
	String get logs => 'Logs';

	/// en: 'Allowed'
	String get granted => 'Allowed';

	/// en: 'Not allowed'
	String get missing => 'Not allowed';
}

// Path: presets
class Translations$presets$en {
	Translations$presets$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Copies'
	String get title => 'Copies';

	/// en: 'New copy'
	String get newTitle => 'New copy';

	/// en: 'No copies yet'
	String get empty => 'No copies yet';

	/// en: 'Create a copy'
	String get create => 'Create a copy';

	/// en: 'Name'
	String get name => 'Name';

	/// en: 'Monthly backup'
	String get nameHint => 'Monthly backup';

	/// en: 'Save'
	String get save => 'Save';

	/// en: 'Delete'
	String get delete => 'Delete';

	/// en: 'Edit'
	String get edit => 'Edit';

	/// en: 'Run'
	String get run => 'Run';

	/// en: 'Compare'
	String get compare => 'Compare';

	/// en: 'From'
	String get source => 'From';

	/// en: 'To'
	String get destination => 'To';

	/// en: 'Another folder'
	String get addPair => 'Another folder';

	/// en: 'Remove'
	String get remove => 'Remove';

	/// en: 'Clear'
	String get clear => 'Clear';

	/// en: 'Mode'
	String get mode => 'Mode';

	/// en: 'Match source'
	String get mirror => 'Match source';

	/// en: 'New and changed'
	String get additive => 'New and changed';

	/// en: 'Compare contents by hash'
	String get deepCheck => 'Compare contents by hash';

	/// en: 'Slower: reads every file in the source and the copy. Finds edits that kept the size and date, and damage on the disk.'
	String get deepCheckHint => 'Slower: reads every file in the source and the copy. Finds edits that kept the size and date, and damage on the disk.';

	/// en: 'Copy the folder'
	String get copyFolder => 'Copy the folder';

	/// en: 'Copy only the contents'
	String get copyContents => 'Copy only the contents';

	/// en: 'The folder is copied into the chosen place under its own name and then matches the source'
	String get mirrorHint => 'The folder is copied into the chosen place under its own name and then matches the source';

	/// en: 'The folder is copied into the chosen place under its own name. New and changed files are added there, older files stay'
	String get additiveHint => 'The folder is copied into the chosen place under its own name. New and changed files are added there, older files stay';

	/// en: 'Only what is inside the folder is copied into the chosen place, and it then matches the source: extras there are removed'
	String get contentsMirrorHint => 'Only what is inside the folder is copied into the chosen place, and it then matches the source: extras there are removed';

	/// en: 'Only what is inside the folder is copied into the chosen place. New and changed files are added, older files stay'
	String get contentsAdditiveHint => 'Only what is inside the folder is copied into the chosen place. New and changed files are added, older files stay';

	/// en: 'Choose a folder on each side'
	String get needBoth => 'Choose a folder on each side';

	/// en: 'Choose the folder to copy on the left'
	String get needSource => 'Choose the folder to copy on the left';

	/// en: 'Choose the folder or disk to put it in on the right'
	String get needDestination => 'Choose the folder or disk to put it in on the right';

	/// en: 'The folders on the left and right must be different'
	String get sameFolder => 'The folders on the left and right must be different';

	/// en: 'Name the copy'
	String get needName => 'Name the copy';

	/// en: '{count} folders'
	String pairCount({required Object count}) => '${count} folders';

	/// en: 'Delete this copy?'
	String get deleteTitle => 'Delete this copy?';

	/// en: 'The saved folders are removed. Files on disk stay.'
	String get deleteBody => 'The saved folders are removed. Files on disk stay.';

	/// en: 'Cancel'
	String get cancel => 'Cancel';

	late final Translations$presets$help$en help = Translations$presets$help$en.internal(_root);
}

// Path: compare
class Translations$compare$en {
	Translations$compare$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Compare'
	String get title => 'Compare';

	/// en: 'Comparing files: {percent}%'
	String checking({required Object percent}) => 'Comparing files: ${percent}%';

	/// en: 'Pair {n} of {total}'
	String pairOf({required Object n, required Object total}) => 'Pair ${n} of ${total}';

	/// en: 'New'
	String get added => 'New';

	/// en: 'Changed'
	String get changed => 'Changed';

	/// en: 'Removed'
	String get removed => 'Removed';

	/// en: 'No differences'
	String get empty => 'No differences';

	/// en: 'New and changed leaves these files in place when you run the copy.'
	String get kept => 'New and changed leaves these files in place when you run the copy.';

	/// en: 'There is no copy of this folder on the disk yet, so everything in the source counts as new.'
	String get noCopy => 'There is no copy of this folder on the disk yet, so everything in the source counts as new.';
}

// Path: sync
class Translations$sync$en {
	Translations$sync$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Sync'
	String get title => 'Sync';

	/// en: 'Looking through folders'
	String get scanning => 'Looking through folders';

	/// en: 'Checking contents'
	String get checking => 'Checking contents';

	/// en: 'Opening folders'
	String get openingFolders => 'Opening folders';

	/// en: 'Reading the source'
	String get readingSource => 'Reading the source';

	/// en: 'Reading the copy'
	String get readingDestination => 'Reading the copy';

	/// en: 'Preparing the plan'
	String get planning => 'Preparing the plan';

	/// en: 'Verifying the copy'
	String get verifying => 'Verifying the copy';

	/// en: 'Found: {count}'
	String found({required Object count}) => 'Found: ${count}';

	/// en: 'Finishing up…'
	String get finishing => 'Finishing up…';

	/// en: 'Copying'
	String get copying => 'Copying';

	/// en: 'Removing extra files'
	String get deleting => 'Removing extra files';

	/// en: 'Done'
	String get done => 'Done';

	/// en: 'Could not finish'
	String get error => 'Could not finish';

	/// en: 'Cancelled'
	String get cancelled => 'Cancelled';

	/// en: 'Cancel'
	String get cancel => 'Cancel';

	/// en: 'Close'
	String get close => 'Close';

	/// en: 'Now'
	String get now => 'Now';

	/// en: '{done} of {total}'
	String progress({required Object done, required Object total}) => '${done} of ${total}';

	/// en: 'About {time} left'
	String remaining({required Object time}) => 'About ${time} left';

	/// en: '{n} h'
	String hoursShort({required Object n}) => '${n} h';

	/// en: '{n} min'
	String minutesShort({required Object n}) => '${n} min';

	/// en: '{n} s'
	String secondsShort({required Object n}) => '${n} s';

	/// en: 'Same name'
	String get conflictTitle => 'Same name';

	/// en: '“{name}” is already on the disk.'
	String conflictBody({required Object name}) => '“${name}” is already on the disk.';

	/// en: 'Replace'
	String get conflictReplace => 'Replace';

	/// en: 'Keep both'
	String get conflictKeepBoth => 'Keep both';

	/// en: 'Skip'
	String get conflictSkip => 'Skip';

	/// en: 'Apply to all'
	String get conflictApplyToAll => 'Apply to all';

	/// en: 'Remove extra files?'
	String get deleteTitle => 'Remove extra files?';

	/// en: 'Files that are not in the source: {count}. They will be removed from “{path}”.'
	String deleteBody({required Object count, required Object path}) => 'Files that are not in the source: ${count}. They will be removed from “${path}”.';

	/// en: 'Remove and copy'
	String get deleteConfirm => 'Remove and copy';
}

// Path: about
class Translations$about$en {
	Translations$about$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'About'
	String get title => 'About';

	/// en: 'Why it exists'
	String get goalTitle => 'Why it exists';

	/// en: 'copi copies local folders onto another disk for you. Choose the folders you usually drag by hand, save a copy, and run it again next time.'
	String get goal => 'copi copies local folders onto another disk for you. Choose the folders you usually drag by hand, save a copy, and run it again next time.';

	/// en: 'What it does'
	String get canTitle => 'What it does';

	/// en: 'It remembers folder pairs and copies everything inside: ordinary files, hidden files, and links. You can copy the folder itself or only its contents. Before a run, compare shows new, changed, and removed files. New and changed files are copied again. Match source removes anything the folder no longer has. Progress stays on screen, and you can cancel.'
	String get can => 'It remembers folder pairs and copies everything inside: ordinary files, hidden files, and links. You can copy the folder itself or only its contents. Before a run, compare shows new, changed, and removed files. New and changed files are copied again. Match source removes anything the folder no longer has. Progress stays on screen, and you can cancel.';

	/// en: 'Limits'
	String get limitsTitle => 'Limits';

	/// en: 'A file counts as the same when its size and date match. Contents are compared by hash only if you turn that on for the copy. Every written file is checked against the source after copying. A link is copied as a link, so a file outside the folder is not pulled in. Finder tags, permissions, and other macOS attributes are not copied. Windows is not supported yet.'
	String get limits => 'A file counts as the same when its size and date match. Contents are compared by hash only if you turn that on for the copy. Every written file is checked against the source after copying. A link is copied as a link, so a file outside the folder is not pulled in. Finder tags, permissions, and other macOS attributes are not copied. Windows is not supported yet.';
}

// Path: logs
class Translations$logs$en {
	Translations$logs$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Logs'
	String get title => 'Logs';

	/// en: 'Show the log file in Finder'
	String get showFile => 'Show the log file in Finder';
}

// Path: errors
class Translations$errors$en {
	Translations$errors$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'The destination disk is unavailable. Nothing was deleted.'
	String get destinationUnavailable => 'The destination disk is unavailable. Nothing was deleted.';

	/// en: 'Source and destination are the same folder.'
	String get sameLocation => 'Source and destination are the same folder.';

	/// en: 'A folder could not be opened. Nothing was copied.'
	String get accessDenied => 'A folder could not be opened. Nothing was copied.';

	/// en: 'A file could not be handled. What was already done stays on the disk.'
	String get fileFailed => 'A file could not be handled. What was already done stays on the disk.';

	/// en: 'A copied file did not match the source. The bad copy was removed, what was already done stays on the disk.'
	String get verificationFailed => 'A copied file did not match the source. The bad copy was removed, what was already done stays on the disk.';

	/// en: 'The folder permission could not be saved.'
	String get bookmark => 'The folder permission could not be saved.';
}

// Path: home.roots
class Translations$home$roots$en {
	Translations$home$roots$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Home'
	String get home => 'Home';

	/// en: 'Desktop'
	String get desktop => 'Desktop';

	/// en: 'Documents'
	String get documents => 'Documents';

	/// en: 'Downloads'
	String get downloads => 'Downloads';
}

// Path: presets.help
class Translations$presets$help$en {
	Translations$presets$help$en.internal(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'How to use'
	String get title => 'How to use';

	/// en: 'From and to'
	String get chooseTitle => 'From and to';

	/// en: 'On the left, choose the folder to copy. On the right, choose the folder or disk to put it in. Tap a name to select the folder. The arrow only opens it. Tap the same row again, or the cross on the chip, to clear the choice.'
	String get choose => 'On the left, choose the folder to copy. On the right, choose the folder or disk to put it in. Tap a name to select the folder. The arrow only opens it. Tap the same row again, or the cross on the chip, to clear the choice.';

	/// en: 'What to copy'
	String get scopeTitle => 'What to copy';

	/// en: 'Copy the folder puts that folder into the chosen place under its own name. Copy only the contents moves what is inside, without that folder. The choice applies to the whole copy.'
	String get scope => 'Copy the folder puts that folder into the chosen place under its own name. Copy only the contents moves what is inside, without that folder. The choice applies to the whole copy.';

	/// en: 'Mode'
	String get modeTitle => 'Mode';

	/// en: 'Match source makes the copy the same as the source and removes extras where it lands. New and changed adds new and changed files and leaves older files in place.'
	String get mode => 'Match source makes the copy the same as the source and removes extras where it lands. New and changed adds new and changed files and leaves older files in place.';

	/// en: 'Several folders'
	String get moreTitle => 'Several folders';

	/// en: 'Another folder remembers the current pair and clears the choice so you can pick the next one. Every pair is saved under one name and runs together. With a single folder you can skip that button: Save takes whatever is selected now.'
	String get more => 'Another folder remembers the current pair and clears the choice so you can pick the next one. Every pair is saved under one name and runs together. With a single folder you can skip that button: Save takes whatever is selected now.';

	/// en: 'Same names'
	String get sameNameTitle => 'Same names';

	/// en: 'If the disk already has a file with that name, copying asks you to replace it, keep both, or skip it. Keep both adds “ (1)” to the copy’s name. Apply to all repeats the choice for the rest of the run. In Match source, that “ (1)” copy is removed on the next run, because it is not in the source.'
	String get sameName => 'If the disk already has a file with that name, copying asks you to replace it, keep both, or skip it. Keep both adds “ (1)” to the copy’s name. Apply to all repeats the choice for the rest of the run. In Match source, that “ (1)” copy is removed on the next run, because it is not in the source.';
}

/// The flat map containing all translations for locale <en>.
/// Only for edge cases! For simple maps, use the map function of this library.
///
/// The Dart AOT compiler has issues with very large switch statements,
/// so the map is split into smaller functions (512 entries each).
extension on Translations {
	dynamic _flatMapFunction(String path) {
		return switch (path) {
			'appName' => 'copi',
			'home.presets' => 'Copies',
			'home.settings' => 'Settings',
			'home.noAccess' => 'No access',
			'home.allow' => 'Allow',
			'home.empty' => 'Empty',
			'home.disks' => 'Disks',
			'home.roots.home' => 'Home',
			'home.roots.desktop' => 'Desktop',
			'home.roots.documents' => 'Documents',
			'home.roots.downloads' => 'Downloads',
			'settings.title' => 'Settings',
			'settings.accent' => 'Accent',
			'settings.language' => 'Language',
			'settings.files' => 'Files and logs',
			'settings.showHidden' => 'Show hidden files',
			'settings.hideLogPaths' => 'Hide paths in log files',
			'settings.russian' => 'Русский',
			'settings.english' => 'English',
			'settings.permissions' => 'Folders',
			'settings.version' => 'Version',
			'settings.logs' => 'Logs',
			'settings.granted' => 'Allowed',
			'settings.missing' => 'Not allowed',
			'presets.title' => 'Copies',
			'presets.newTitle' => 'New copy',
			'presets.empty' => 'No copies yet',
			'presets.create' => 'Create a copy',
			'presets.name' => 'Name',
			'presets.nameHint' => 'Monthly backup',
			'presets.save' => 'Save',
			'presets.delete' => 'Delete',
			'presets.edit' => 'Edit',
			'presets.run' => 'Run',
			'presets.compare' => 'Compare',
			'presets.source' => 'From',
			'presets.destination' => 'To',
			'presets.addPair' => 'Another folder',
			'presets.remove' => 'Remove',
			'presets.clear' => 'Clear',
			'presets.mode' => 'Mode',
			'presets.mirror' => 'Match source',
			'presets.additive' => 'New and changed',
			'presets.deepCheck' => 'Compare contents by hash',
			'presets.deepCheckHint' => 'Slower: reads every file in the source and the copy. Finds edits that kept the size and date, and damage on the disk.',
			'presets.copyFolder' => 'Copy the folder',
			'presets.copyContents' => 'Copy only the contents',
			'presets.mirrorHint' => 'The folder is copied into the chosen place under its own name and then matches the source',
			'presets.additiveHint' => 'The folder is copied into the chosen place under its own name. New and changed files are added there, older files stay',
			'presets.contentsMirrorHint' => 'Only what is inside the folder is copied into the chosen place, and it then matches the source: extras there are removed',
			'presets.contentsAdditiveHint' => 'Only what is inside the folder is copied into the chosen place. New and changed files are added, older files stay',
			'presets.needBoth' => 'Choose a folder on each side',
			'presets.needSource' => 'Choose the folder to copy on the left',
			'presets.needDestination' => 'Choose the folder or disk to put it in on the right',
			'presets.sameFolder' => 'The folders on the left and right must be different',
			'presets.needName' => 'Name the copy',
			'presets.pairCount' => ({required Object count}) => '${count} folders',
			'presets.deleteTitle' => 'Delete this copy?',
			'presets.deleteBody' => 'The saved folders are removed. Files on disk stay.',
			'presets.cancel' => 'Cancel',
			'presets.help.title' => 'How to use',
			'presets.help.chooseTitle' => 'From and to',
			'presets.help.choose' => 'On the left, choose the folder to copy. On the right, choose the folder or disk to put it in. Tap a name to select the folder. The arrow only opens it. Tap the same row again, or the cross on the chip, to clear the choice.',
			'presets.help.scopeTitle' => 'What to copy',
			'presets.help.scope' => 'Copy the folder puts that folder into the chosen place under its own name. Copy only the contents moves what is inside, without that folder. The choice applies to the whole copy.',
			'presets.help.modeTitle' => 'Mode',
			'presets.help.mode' => 'Match source makes the copy the same as the source and removes extras where it lands. New and changed adds new and changed files and leaves older files in place.',
			'presets.help.moreTitle' => 'Several folders',
			'presets.help.more' => 'Another folder remembers the current pair and clears the choice so you can pick the next one. Every pair is saved under one name and runs together. With a single folder you can skip that button: Save takes whatever is selected now.',
			'presets.help.sameNameTitle' => 'Same names',
			'presets.help.sameName' => 'If the disk already has a file with that name, copying asks you to replace it, keep both, or skip it. Keep both adds “ (1)” to the copy’s name. Apply to all repeats the choice for the rest of the run. In Match source, that “ (1)” copy is removed on the next run, because it is not in the source.',
			'compare.title' => 'Compare',
			'compare.checking' => ({required Object percent}) => 'Comparing files: ${percent}%',
			'compare.pairOf' => ({required Object n, required Object total}) => 'Pair ${n} of ${total}',
			'compare.added' => 'New',
			'compare.changed' => 'Changed',
			'compare.removed' => 'Removed',
			'compare.empty' => 'No differences',
			'compare.kept' => 'New and changed leaves these files in place when you run the copy.',
			'compare.noCopy' => 'There is no copy of this folder on the disk yet, so everything in the source counts as new.',
			'sync.title' => 'Sync',
			'sync.scanning' => 'Looking through folders',
			'sync.checking' => 'Checking contents',
			'sync.openingFolders' => 'Opening folders',
			'sync.readingSource' => 'Reading the source',
			'sync.readingDestination' => 'Reading the copy',
			'sync.planning' => 'Preparing the plan',
			'sync.verifying' => 'Verifying the copy',
			'sync.found' => ({required Object count}) => 'Found: ${count}',
			'sync.finishing' => 'Finishing up…',
			'sync.copying' => 'Copying',
			'sync.deleting' => 'Removing extra files',
			'sync.done' => 'Done',
			'sync.error' => 'Could not finish',
			'sync.cancelled' => 'Cancelled',
			'sync.cancel' => 'Cancel',
			'sync.close' => 'Close',
			'sync.now' => 'Now',
			'sync.progress' => ({required Object done, required Object total}) => '${done} of ${total}',
			'sync.remaining' => ({required Object time}) => 'About ${time} left',
			'sync.hoursShort' => ({required Object n}) => '${n} h',
			'sync.minutesShort' => ({required Object n}) => '${n} min',
			'sync.secondsShort' => ({required Object n}) => '${n} s',
			'sync.conflictTitle' => 'Same name',
			'sync.conflictBody' => ({required Object name}) => '“${name}” is already on the disk.',
			'sync.conflictReplace' => 'Replace',
			'sync.conflictKeepBoth' => 'Keep both',
			'sync.conflictSkip' => 'Skip',
			'sync.conflictApplyToAll' => 'Apply to all',
			'sync.deleteTitle' => 'Remove extra files?',
			'sync.deleteBody' => ({required Object count, required Object path}) => 'Files that are not in the source: ${count}. They will be removed from “${path}”.',
			'sync.deleteConfirm' => 'Remove and copy',
			'about.title' => 'About',
			'about.goalTitle' => 'Why it exists',
			'about.goal' => 'copi copies local folders onto another disk for you. Choose the folders you usually drag by hand, save a copy, and run it again next time.',
			'about.canTitle' => 'What it does',
			'about.can' => 'It remembers folder pairs and copies everything inside: ordinary files, hidden files, and links. You can copy the folder itself or only its contents. Before a run, compare shows new, changed, and removed files. New and changed files are copied again. Match source removes anything the folder no longer has. Progress stays on screen, and you can cancel.',
			'about.limitsTitle' => 'Limits',
			'about.limits' => 'A file counts as the same when its size and date match. Contents are compared by hash only if you turn that on for the copy. Every written file is checked against the source after copying. A link is copied as a link, so a file outside the folder is not pulled in. Finder tags, permissions, and other macOS attributes are not copied. Windows is not supported yet.',
			'logs.title' => 'Logs',
			'logs.showFile' => 'Show the log file in Finder',
			'errors.destinationUnavailable' => 'The destination disk is unavailable. Nothing was deleted.',
			'errors.sameLocation' => 'Source and destination are the same folder.',
			'errors.accessDenied' => 'A folder could not be opened. Nothing was copied.',
			'errors.fileFailed' => 'A file could not be handled. What was already done stays on the disk.',
			'errors.verificationFailed' => 'A copied file did not match the source. The bad copy was removed, what was already done stays on the disk.',
			'errors.bookmark' => 'The folder permission could not be saved.',
			_ => null,
		};
	}
}
