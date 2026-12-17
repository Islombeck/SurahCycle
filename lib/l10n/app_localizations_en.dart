// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'SurahCycle';

  @override
  String get homeTab => 'Home';

  @override
  String get surahsTab => 'Surahs';

  @override
  String get learningTab => 'Learning';

  @override
  String get statisticsTab => 'Statistics';

  @override
  String get settingsTab => 'Settings';

  @override
  String get historyTitle => 'History';

  @override
  String recommendationRank(int rank) {
    return 'Recommendation $rank';
  }

  @override
  String get activeSurahsTitle => 'Active surahs';

  @override
  String get noActiveSurahs =>
      'Select mastered surahs and add them to rotation.';

  @override
  String get contentUnavailableTitle => 'Quran content is not downloaded yet';

  @override
  String get contentUnavailableBody =>
      'The verified surah catalog is available offline. Ayah text and translations are not downloaded yet; rotation and learning stages still work.';

  @override
  String get refreshContent => 'Check source';

  @override
  String get sourceUnavailable => 'A verified source is not connected yet';

  @override
  String get prayerContextTitle => 'Prayer context';

  @override
  String get fajr => 'Fajr';

  @override
  String get dhuhr => 'Dhuhr';

  @override
  String get jumuah => 'Jumuah';

  @override
  String get asr => 'Asr';

  @override
  String get maghrib => 'Maghrib';

  @override
  String get isha => 'Isha';

  @override
  String get witr => 'Witr';

  @override
  String get nafl => 'Nafl';

  @override
  String get qada => 'Qada';

  @override
  String get selectPrayer => 'Select prayer';

  @override
  String get surahMarked => 'Surah marked';

  @override
  String get undo => 'Undo';

  @override
  String get doneForCycle => 'Complete';

  @override
  String get recitedInThisPrayer => 'Recited in this prayer';

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get learningNotificationTitle => 'Quiet Learning reminder';

  @override
  String get learningNotificationSubtitle =>
      'A silent notification showing what to review next. Off by default.';

  @override
  String get learningNotificationPermissionDenied =>
      'Notification permission was not granted, so the reminder stays off.';

  @override
  String recitationsRemaining(int count) {
    return '$count×';
  }

  @override
  String ayahCount(int count) {
    return '$count ayahs';
  }

  @override
  String surahNumber(int number) {
    return 'Surah $number';
  }

  @override
  String get searchSurahs => 'Search by number or name';

  @override
  String get noSearchResults => 'No surahs match this search.';

  @override
  String get masteredOnly => 'Mastered';

  @override
  String get activeRotation => 'In rotation';

  @override
  String get inactiveRotation => 'Paused';

  @override
  String get addToMastered => 'Add to mastered';

  @override
  String get removeFromRotation => 'Pause';

  @override
  String get returnToRotation => 'Return to rotation';

  @override
  String get editAlias => 'Edit name';

  @override
  String get aliasHint => 'Your surah name';

  @override
  String get save => 'Save';

  @override
  String get cancel => 'Cancel';

  @override
  String get confirm => 'Confirm';

  @override
  String get delete => 'Delete';

  @override
  String get deleteHistoryConfirm =>
      'Delete this entry? Balance will be rebuilt from saved events.';

  @override
  String get emptyHistory => 'No recitations yet.';

  @override
  String get normalRecitation => 'Regular';

  @override
  String get qadaRecitation => 'Qada';

  @override
  String get totalRecitations => 'Total recitations';

  @override
  String get lastUsed => 'Last recitation';

  @override
  String get never => 'Not recited yet';

  @override
  String get prayerBreakdown => 'By prayer';

  @override
  String get noStatistics =>
      'Statistics will appear after the first recitation.';

  @override
  String get currentLearning => 'Currently learning';

  @override
  String get showOnHome => 'Show on Home';

  @override
  String get startLearning => 'Start learning';

  @override
  String get repeated => 'Repeated';

  @override
  String get learned => 'Learned';

  @override
  String newAyah(int number) {
    return 'New ayah $number';
  }

  @override
  String cumulativeRange(int end) {
    return 'Review ayahs 1–$end';
  }

  @override
  String get learningRolledBack =>
      'After 72 hours without review, the stage moved back once.';

  @override
  String get learningCompletedTitle => 'Surah learned';

  @override
  String get learningCompletedBody => 'Add it to active rotation?';

  @override
  String get completeAndAdd => 'Complete and add';

  @override
  String get darkMode => 'Dark theme';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get advancedSettings => 'Advanced settings';

  @override
  String get balanceAdjustment => 'Balance adjustment';

  @override
  String get balanceAdjustmentBody =>
      'Use only to migrate an existing balance. Recitation history will not change.';

  @override
  String get shiftPlusOne => 'Shift balance +1';

  @override
  String get shiftMinusOne => 'Shift balance −1';

  @override
  String get balanceConfirm =>
      'Change only this surah\'s balance? Historical statistics stay unchanged.';

  @override
  String get exportData => 'Export data';

  @override
  String get exportPrepared =>
      'The export boundary is ready; file sharing is planned for the next sprint.';

  @override
  String get sourceMetadata => 'Data source';

  @override
  String get offlineReady => 'Works offline';

  @override
  String get retry => 'Retry';

  @override
  String get errorGeneric => 'The action could not be completed';

  @override
  String get registrationContextChanged =>
      'The date or prayer changed. Nothing was marked. Repeat the action for the selected prayer.';

  @override
  String get loading => 'Loading…';

  @override
  String get noLearningSurahs => 'No surahs are being learned.';

  @override
  String get openHistory => 'Open history';

  @override
  String aheadBy(int count) {
    return 'Ahead by $count';
  }

  @override
  String get statisticsFilter => 'Prayer filter';

  @override
  String get allPrayers => 'All prayers';

  @override
  String get isQadaLabel => 'Make-up prayer';

  @override
  String get reorderHint => 'Long-press and drag to reorder';

  @override
  String get selectSurah => 'Select a surah';

  @override
  String get contentIntegrityNotice =>
      'Text and metadata are shown unchanged only after loading them from a verified source.';

  @override
  String get editSegmentation => 'Recitation parts';

  @override
  String get wholeSurah => 'Whole surah';

  @override
  String partLabel(Object number) {
    return 'Part $number';
  }

  @override
  String ayahRange(int start, int end) {
    return 'Ayahs $start–$end';
  }

  @override
  String rakaatSpan(Object count) {
    return 'Rakaats: $count';
  }

  @override
  String get selectCoverage => 'Select the recited parts';

  @override
  String splitIntoParts(Object count) {
    return 'Split into $count parts';
  }

  @override
  String get automaticBoundaries => 'Automatic boundaries';

  @override
  String get manualBoundaries => 'Edit boundaries';

  @override
  String schemeVersion(Object version) {
    return 'Version $version';
  }

  @override
  String get recitationActions => 'Recitation actions';

  @override
  String get fullEquivalentRecitations => 'Full-surah equivalents';

  @override
  String dueSurahsCount(Object count) {
    return 'Due: $count';
  }

  @override
  String get widgetPart => 'Part';

  @override
  String get widgetAyah => 'Ayah';

  @override
  String get widgetAyahs => 'Ayahs';

  @override
  String get widgetOpenAppToLoadText => 'Open SurahCycle to load verified text';

  @override
  String get customParts => 'Custom';

  @override
  String get customPartCount => 'Number of parts';

  @override
  String customPartCountRange(int max) {
    return 'From 1 to $max';
  }

  @override
  String get customPartCountInvalid => 'Enter a valid number of parts';

  @override
  String get fatihaRotationExcluded =>
      'Al-Fatiha remains mastered but is excluded from the regular rotation.';

  @override
  String get completeLearningOnly => 'Complete learning';

  @override
  String get arabicTextOfflineReady =>
      'Verified Tanzil Arabic text is available offline.';

  @override
  String get quranTranslation => 'Quran translation';

  @override
  String get translationLanguage => 'Translation language';

  @override
  String get translationLanguageRussian => 'Russian';

  @override
  String get translationLanguageUzbek => 'Uzbek';

  @override
  String get chooseTranslation => 'Choose a translation in Settings';

  @override
  String get noTranslationsForLanguage =>
      'QuranEnc currently has no available verified translations for this language. Arabic remains available offline.';

  @override
  String get additionalUzbekTranslationsUnavailable =>
      'Al-Mukhtasar (uzbek_mokhtasar) and Al-Muyassar (uzbek_moyassar): official catalog keys are confirmed, but their API corpora are not currently available.';

  @override
  String get translationCatalogError =>
      'The official QuranEnc translation list could not be loaded.';

  @override
  String get translationNoNetwork =>
      'No network connection. Previously downloaded translations remain available offline.';

  @override
  String get translationSourceError =>
      'The translation source rejected the request. Try again later.';

  @override
  String get translationValidationFailed =>
      'The source response is corrupt or failed validation. It was not stored.';

  @override
  String get translationCatalogFromCache =>
      'Showing the saved offline catalog.';

  @override
  String get translationRefreshFailedCached =>
      'The source could not be refreshed; saved verified data was left unchanged.';

  @override
  String get translationNotSelected => 'No translation selected';

  @override
  String get translationCachedOffline =>
      'The selected translation is cached for offline reading as surahs are opened.';

  @override
  String get translationUnavailableOffline =>
      'The translation for this ayah is not stored yet. Arabic remains available while it downloads in the background.';

  @override
  String get clearTranslation => 'Clear translation selection';

  @override
  String get translationSelectionInvalid =>
      'The saved translation selection is invalid or no longer supported. Arabic remains available.';

  @override
  String get translationVersionChanged =>
      'The selected translation version has changed. Confirm the new version in Settings; Arabic remains available.';

  @override
  String translationUpdateAvailable(String version) {
    return 'A new version of the selected translation is available: v$version. It will update only if you choose it.';
  }

  @override
  String useTranslationVersion(String version) {
    return 'Use v$version';
  }

  @override
  String get tanzilTextMetadata =>
      'Tanzil Project · Uthmani Quran Text v1.1 · CC BY 3.0';

  @override
  String get tanzilTransliterationMetadata =>
      'Tanzil · English Transliteration · 2010-09-06 snapshot · 6,236 ayahs';

  @override
  String get transliterationNonCommercialNotice =>
      'The transliteration dataset permits non-commercial use only; a commercial production release requires separate permission.';

  @override
  String get quranDisplayLayers => 'Quran text layers';

  @override
  String get showArabicText => 'Show Arabic text';

  @override
  String get showTransliteration => 'Show transliteration';

  @override
  String get transliterationProfile => 'Transliteration profile';

  @override
  String get transliterationProfileLatinTanzil => 'Latin — Tanzil';

  @override
  String get transliterationProfileCyrillic => 'Cyrillic';

  @override
  String get transliterationProfileCyrillicUnavailable =>
      'Cyrillic — a verified source has not been connected yet';

  @override
  String get showTranslation => 'Show translation';

  @override
  String get transliterationSourceShort =>
      'Latin transliteration · Tanzil · offline';

  @override
  String get transliterationUnavailable =>
      'Verified transliteration is unavailable.';

  @override
  String get prayerTimesTitle => 'Prayer times';

  @override
  String get prayerRegion => 'Region';

  @override
  String get selectPrayerRegion => 'Choose a region manually';

  @override
  String get useMyLocation => 'Use my location';

  @override
  String get locationOptionalNotice =>
      'Optional. Location is requested only after this tap, with no background access.';

  @override
  String get prayerContextMode => 'Marking context';

  @override
  String get prayerModeManual => 'Manual mode';

  @override
  String get prayerModeAutomatic => 'Automatic';

  @override
  String get useJumuahForNextRecitation => 'Use Jumuah for next recitation';

  @override
  String get automaticPrayerSafetyNotice =>
      'Automatic selection works only with a fresh reliable schedule. From sunrise until Dhuhr, marking requires a manual choice.';

  @override
  String get allowCalculatedFallback => 'Allow local calculation';

  @override
  String get calculatedFallbackNotice =>
      'This is a separate calculated source, not an official OMI timetable. Defaults: Karachi and Hanafi Asr.';

  @override
  String get calculatedFallbackCoordinatesUnavailable =>
      'Local calculation is unavailable for this provider region because no separately audited coordinates are stored.';

  @override
  String get calculationMethod => 'Calculation method';

  @override
  String get asrHanafi => 'Asr: Hanafi';

  @override
  String get asrStandard => 'Asr: standard';

  @override
  String get manualMinuteAdjustments => 'Manual minute adjustments';

  @override
  String get rawTimesPreserved =>
      'Raw source times are preserved; adjusted values are shown separately.';

  @override
  String minuteAdjustment(int value) {
    return 'Adjustment: $value min';
  }

  @override
  String get decreaseMinute => 'Decrease by one minute';

  @override
  String get increaseMinute => 'Increase by one minute';

  @override
  String get locationCalculationEnabled =>
      'Location saved for local calculation.';

  @override
  String get locationServicesDisabled =>
      'Location services are off. Choose a region manually.';

  @override
  String get locationDeniedChooseRegion =>
      'Location access was not granted. Choose a region manually.';

  @override
  String get locationOutsideUzbekistan =>
      'No verified timezone setting exists for this point. Choose a region manually.';

  @override
  String get locationFailedChooseRegion =>
      'Location could not be obtained. Choose a region manually.';

  @override
  String get prayerScheduleToday => 'Today\'s schedule';

  @override
  String get sunrise => 'Sunrise';

  @override
  String get prayerSource => 'Source';

  @override
  String get prayerUpdated => 'Updated';

  @override
  String get asrSchool => 'Asr school';

  @override
  String get timesManuallyAdjusted =>
      'Times were adjusted manually; raw values are preserved.';

  @override
  String get prayerOfflineCache => 'Using a fresh offline cache.';

  @override
  String get refreshPrayerSchedule => 'Refresh current and next month';

  @override
  String prayerStartsAt(String start) {
    return 'From $start';
  }

  @override
  String prayerTimeRange(String start, String end) {
    return '$start–$end';
  }

  @override
  String nextPrayerAt(String prayer, String time) {
    return 'Next: $prayer at $time';
  }

  @override
  String get betweenPrayers => 'Between prayers';

  @override
  String get prayerScheduleStale =>
      'The schedule is stale — automatic selection is disabled';

  @override
  String get prayerScheduleUnavailable =>
      'Schedule unavailable — choose a prayer manually';

  @override
  String widgetManualPrayerContext(String prayer) {
    return 'Manual: $prayer · Rotation';
  }

  @override
  String widgetAutomaticPrayerContext(String prayer) {
    return '$prayer · Auto · Rotation';
  }

  @override
  String widgetAutomaticPrayerRange(String prayer, String start, String end) {
    return '$prayer · $start–$end · Rotation';
  }

  @override
  String widgetAutomaticPrayerStart(String prayer, String start) {
    return '$prayer · from $start · Rotation';
  }

  @override
  String get widgetSelectPrayerInApp => 'Choose a prayer in SurahCycle';

  @override
  String get widgetActionNotCompleted =>
      'Could not mark. Current data restored.';

  @override
  String get learningHow => 'How do you want to learn?';

  @override
  String get learningClassic => 'Classic';

  @override
  String get learningChunked => 'In chunks';

  @override
  String get learningChunkedRecommended =>
      'Chunks are usually easier for a long surah. You can change this choice.';

  @override
  String get learningTargetRange => 'Learning range';

  @override
  String get learningTargetStart => 'First ayah';

  @override
  String get learningTargetEnd => 'Last ayah';

  @override
  String get learningBlockSize => 'Block size';

  @override
  String get learningCustomBlockSize => 'Custom size';

  @override
  String get changeLearningPlan => 'Change plan';

  @override
  String get confirmPlanChangeTitle => 'Start a new cycle?';

  @override
  String get confirmPlanChangeBody =>
      'Current progress will restart with the new plan. Learning history will be preserved.';

  @override
  String learningReviewRange(int start, int end) {
    return 'Review ayahs $start–$end';
  }

  @override
  String learningBridgeRange(int start, int end) {
    return 'Bridge blocks · ayahs $start–$end';
  }

  @override
  String learningSectionReview(int start, int end) {
    return 'Review section · ayahs $start–$end';
  }

  @override
  String learningFinalReview(int start, int end) {
    return 'Final review · ayahs $start–$end';
  }

  @override
  String get rangeCompletedTitle => 'Range completed';

  @override
  String get rangeCompletedBody =>
      'The learned range was saved. The whole surah was not marked as mastered.';

  @override
  String get completeWithoutRotation => 'Complete without rotation';

  @override
  String get addToRotationQuestion => 'Add to rotation?';

  @override
  String get returnToLearning => 'Remove from mastered';

  @override
  String get returnToLearningTitle => 'Return this surah to learning?';

  @override
  String get returnToLearningBody =>
      'The surah will leave rotation. History, statistics, segmentation, and previous scores will remain.';

  @override
  String historyAddedAt(String dateTime) {
    return 'Added $dateTime';
  }

  @override
  String get historyDetailsTitle => 'Recitation details';

  @override
  String get historyOpenDetails => 'Open recitation details';

  @override
  String get historyOccurrenceLabel => 'Recited during';

  @override
  String get historyCoverageLabel => 'Recited passage';

  @override
  String get historyRakaatSpanExplanation =>
      'This is only the number of rakaats spanned by the recitation. Individual ayahs are not mapped to specific rakaats.';

  @override
  String get partLabelOptional => 'Name (optional)';

  @override
  String routineNoQadaPart(String kind) {
    return 'This prayer has no part of kind \"$kind\". A make-up records only the obligatory part, so there would be nothing to mark for Qada here.';
  }

  @override
  String get historyShowDeleted => 'Show deleted';

  @override
  String get historyHideDeleted => 'Hide deleted';

  @override
  String historyDeletedAt(String dateTime) {
    return 'Deleted $dateTime';
  }

  @override
  String get historyRestore => 'Restore';

  @override
  String get historyRestored => 'Entry restored';

  @override
  String get historyNoDeleted => 'No deleted recitations.';

  @override
  String get registrationWhenTitle => 'When and during which prayer';

  @override
  String get registrationNow => 'Now';

  @override
  String get registrationPreviousPrayer => 'Previous prayer';

  @override
  String get registrationYesterday => 'Yesterday';

  @override
  String get registrationChooseDatePrayer => 'Choose date and prayer';

  @override
  String registrationOccurrenceDate(String date) {
    return 'Recitation date: $date';
  }

  @override
  String get prayerRoutines => 'Prayer routines';

  @override
  String get prayerRoutineDescription =>
      'Set the ordered prayer parts, rakaat count, and required surah slots.';

  @override
  String get routineEnabled => 'Use this routine';

  @override
  String get routineEmpty => 'No parts yet. Add the parts you want to track.';

  @override
  String routinePartSummary(int rakaatCount, int slotCount) {
    return '$rakaatCount rakaats · $slotCount surah slots';
  }

  @override
  String get addPrayerPart => 'Add prayer part';

  @override
  String get editPrayerPart => 'Edit prayer part';

  @override
  String get deletePrayerPartTitle => 'Delete prayer part?';

  @override
  String deletePrayerPartBody(String label) {
    return 'Delete “$label”? Nothing you have already recited will change.';
  }

  @override
  String get applyToCurrentPrayerTitle => 'Apply to the current prayer too?';

  @override
  String applyToCurrentPrayerBody(String prayer, String date) {
    return '$prayer, $date still lists this part. It has no readings, so it can be removed from that plan as well.';
  }

  @override
  String applyToCurrentPrayerComposition(String parts) {
    return 'What stays: $parts';
  }

  @override
  String get applyToCurrentPrayerEmpty =>
      'The plan will be rebuilt from the template.';

  @override
  String get applyToCurrentPrayerAction => 'Remove from the current one';

  @override
  String get keepCurrentPrayerUnchanged => 'Leave it as it is';

  @override
  String applyToCurrentPrayerKept(String label) {
    return '“$label” stayed: it already has readings.';
  }

  @override
  String get calendarTitle => 'Calendar';

  @override
  String get openCalendar => 'Open the calendar';

  @override
  String get calendarPreviousMonth => 'Previous month';

  @override
  String get calendarNextMonth => 'Next month';

  @override
  String get calendarLegendOrdinary => 'Ordinary record';

  @override
  String get calendarLegendQada => 'Qada';

  @override
  String get calendarLegendPartial => 'Partly marked';

  @override
  String get calendarNoRecord => 'No mark';

  @override
  String get calendarNoRecordExplanation =>
      'This means nothing was entered, not that a prayer was missed.';

  @override
  String get calendarPartialSuffix => 'partly';

  @override
  String get calendarQadaExplanation =>
      'Qada is shown on the day of the prayer that was made up.';

  @override
  String get calendarQadaFulfilledUnknown =>
      'The day it was actually made up is not stored for earlier records.';

  @override
  String get calendarFutureDay =>
      'A future day. A reading cannot be registered in advance.';

  @override
  String get qadaOriginUnknown => 'The day of the missed prayer is unknown';

  @override
  String historyQadaMadeUpOn(String date) {
    return 'Made up on $date';
  }

  @override
  String get qadaOriginUnknownHint =>
      'For very old debts. The record goes on the day it was made up, and says so.';

  @override
  String get calendarQadaOriginUnknownEntry => 'original day unknown';

  @override
  String get calendarRegisterForDay => 'Register for this day';

  @override
  String pendingRegistrationBanner(String date) {
    return 'Recording for $date';
  }

  @override
  String get pendingRegistrationCancel => 'Back to today';

  @override
  String get pendingRegistrationPickPrayer =>
      'For a past day the prayer is chosen by hand.';

  @override
  String qadaFulfilledOn(String date) {
    return 'Made up on $date';
  }

  @override
  String get qadaFulfilledHint =>
      'The day you actually prayed it. Today by default; change it if you are entering this later.';

  @override
  String get changeQadaFulfilledDate => 'Change the make-up day';

  @override
  String get partKind => 'Part type';

  @override
  String get customPartLabel => 'Custom label';

  @override
  String get customPartLabelRequired => 'Enter a label.';

  @override
  String get rakaatCountLabel => 'Rakaat count';

  @override
  String get positiveNumberRequired => 'Enter a positive number.';

  @override
  String get surahSlotsLabel => 'Required surah slots';

  @override
  String get nonNegativeNumberRequired => 'Enter zero or a positive number.';

  @override
  String get allowsFollowingImam => 'Can be completed by following the imam';

  @override
  String get partKindFard => 'Fard';

  @override
  String get partKindSunnah => 'Sunnah';

  @override
  String get partKindWitr => 'Witr';

  @override
  String get partKindNafl => 'Nafl';

  @override
  String get partKindCustom => 'Custom';

  @override
  String prayerRoutineCurrentPart(String prayer, String part) {
    return '$prayer · $part';
  }

  @override
  String prayerRoutineSlotProgress(int done, int total) {
    return 'Surah slots: $done/$total';
  }

  @override
  String get prayerRoutineComplete => 'Prayer routine complete';

  @override
  String get prayerRoutineManualDeadEnd =>
      'This prayer was chosen by hand, so the next one will not start on its own. Until you choose it, nothing below can be marked.';

  @override
  String get prayerRoutineChooseNextPrayer => 'Choose a prayer';

  @override
  String get prayerRoutineNoAvailableSlot =>
      'The current prayer part has no available surah slot.';

  @override
  String get followedImamAction => 'Followed the imam';

  @override
  String get followedImamConfirmTitle => 'Complete with the imam?';

  @override
  String get followedImamConfirmBody =>
      'This part will be completed without a recitation event or rotation credit.';

  @override
  String get followedImamCompleted => 'Completed by following the imam';

  @override
  String get returnToAutomaticPrayer => 'Back to automatic';

  @override
  String get routineEditFailed => 'Could not save the prayer routine change';

  @override
  String get routineEditConflict =>
      'The prayer routine changed. The current state is shown — please repeat the action.';

  @override
  String get recallModeTitle => 'Memory check';

  @override
  String get recallStartAction => 'Check from memory';

  @override
  String get recallRangeTitle => 'Which ayahs?';

  @override
  String get recallRangeFrom => 'From ayah';

  @override
  String get recallRangeTo => 'To ayah';

  @override
  String get recallRangeInvalid =>
      'The last ayah cannot come before the first.';

  @override
  String get recallBegin => 'Begin';

  @override
  String recallHiddenTitle(int number) {
    return 'Ayah $number';
  }

  @override
  String get recallHiddenHint => 'Recite it from memory, then open the text.';

  @override
  String get recallReveal => 'Show the ayah';

  @override
  String get recallResultRecalled => 'Recalled';

  @override
  String get recallResultWithMistake => 'With a mistake';

  @override
  String get recallResultNotRecalled => 'Did not recall';

  @override
  String get recallSkip => 'Next';

  @override
  String recallProgress(int done, int total) {
    return '$done of $total';
  }

  @override
  String get recallFinishedTitle => 'Check complete';

  @override
  String recallFinishedBody(int recalled, int withMistake, int notRecalled) {
    return 'Recalled: $recalled · With a mistake: $withMistake · Did not recall: $notRecalled';
  }

  @override
  String get recallSelfAssessment =>
      'You grade yourself — the app does not listen to or check your recitation.';

  @override
  String get recallPriorityNote =>
      'Ayahs you marked as a mistake move up in review suggestions. Nothing else changes.';

  @override
  String get recallSaveFailed => 'Could not save the result';

  @override
  String get recallClose => 'Done';

  @override
  String get recallHistoryTitle => 'Memory checks';

  @override
  String get recallNoHistory => 'No checks yet.';

  @override
  String recallSurahSummary(int recalled, int imperfect) {
    return '$recalled recalled · $imperfect to revisit';
  }

  @override
  String get accountTitle => 'Account';

  @override
  String get accountCardSubtitle => 'Signing in does not turn on sync';

  @override
  String get accountOpenAction => 'Open';

  @override
  String get accountSignedOutTitle => 'Not signed in';

  @override
  String get accountSignedOutBody =>
      'Your history lives on this device. Signing in creates an account and nothing more — nothing of yours is uploaded.';

  @override
  String get accountSignInWithGoogle => 'Sign in with Google';

  @override
  String get accountSignInWithYandex => 'Sign in with Yandex';

  @override
  String get accountSignedInTitle => 'Signed in';

  @override
  String accountLinkedProviders(String providers) {
    return 'Connected: $providers';
  }

  @override
  String get accountSignOut => 'Sign out';

  @override
  String get accountSyncOffTitle => 'Sync is off';

  @override
  String get accountSyncOffBody =>
      'Nothing is being uploaded or downloaded. Sync is not available yet, and when it arrives it will stay a separate, explicit choice.';

  @override
  String get accountPreviewButton => 'Check what would be merged';

  @override
  String get accountPreviewTitle => 'What a merge would involve';

  @override
  String accountPreviewCounts(int local, int remote, int shared) {
    return 'On this device only: $local · In the account only: $remote · On both sides: $shared';
  }

  @override
  String accountPreviewConflicts(int count) {
    return 'Disagree: $count';
  }

  @override
  String accountPreviewUndetermined(int count) {
    return 'Cannot be compared: $count';
  }

  @override
  String accountPreviewBackup(String id) {
    return 'A backup was made before checking: $id';
  }

  @override
  String get accountPreviewNoChoiceYet =>
      'A report only: nothing has been sent or changed yet. The decision is below, and it is yours.';

  @override
  String get accountPreviewFailedTitle => 'No report';

  @override
  String get accountPreviewFailedBody =>
      'One of the two sides could not be read. Nothing was changed — try again later.';

  @override
  String get accountChooseMerge => 'Merge with the account';

  @override
  String get accountChooseKeepLocal => 'Keep this device local';

  @override
  String get accountMergeConfirmTitle => 'Merge with the account?';

  @override
  String accountMergeConfirmBody(String id) {
    return 'This device\'s history will be queued for upload. Nothing local is deleted or overwritten. A backup already exists: $id';
  }

  @override
  String get accountMergeConfirmAction => 'Merge';

  @override
  String get accountKeepLocalConfirmTitle => 'Keep this device local?';

  @override
  String get accountKeepLocalConfirmBody =>
      'The account stays for signing in only. Nothing will be sent, and the upload queue will be cleared. You can revisit this later.';

  @override
  String get accountKeepLocalConfirmAction => 'Keep local';

  @override
  String get accountChoiceCancel => 'Cancel';

  @override
  String get accountMergedTitle => 'Merging is on';

  @override
  String get accountMergedBody =>
      'The history is queued. It will upload once there is a network.';

  @override
  String get accountKeptLocalTitle => 'This device stays local';

  @override
  String get accountKeptLocalBody =>
      'Nothing is sent. The account is used for signing in only.';

  @override
  String get accountChoiceFailedTitle => 'The decision was not applied';

  @override
  String get accountChoiceFailedBody =>
      'Nothing changed and sync stayed off. Run the report again and answer once more.';

  @override
  String get accountUnavailableTitle => 'No cloud in this build';

  @override
  String get accountUnavailableBody =>
      'The app works fully without an account.';

  @override
  String get accountMisconfiguredTitle => 'Cloud settings are wrong';

  @override
  String get accountMisconfiguredBody =>
      'This is a problem with the build, not with your connection.';

  @override
  String get accountUnknownTitle => 'Could not reach the account';

  @override
  String get accountUnknownBody =>
      'You may be offline. This does not mean you were signed out.';

  @override
  String get accountMismatchTitle => 'This is a different account';

  @override
  String get accountMismatchBody =>
      'Sign out and sign in with your original account. Your data on this phone is preserved, and syncing with this account is blocked.';

  @override
  String get accountPausedTitle => 'The project is paused';

  @override
  String get accountPausedBody =>
      'The server is answering, but the project has been paused for inactivity and refuses every request, signing in included. It has to be restored in the Appwrite console. Nothing is lost: your changes are waiting in the queue on this phone and will go on their own.';

  @override
  String get accountRetry => 'Try again';

  @override
  String get accountSignInFailed => 'Sign-in did not complete';

  @override
  String get accountSignOutFailed => 'Could not sign out';

  @override
  String get accountProviderGoogle => 'Google';

  @override
  String get accountProviderYandex => 'Yandex';

  @override
  String coverageAlreadyMarked(int count) {
    return 'Already recorded for this prayer: $count. Those parts are unticked — tick them if you read them again.';
  }

  @override
  String get coveragePartAlreadyMarked => 'already recorded';

  @override
  String get accountBackfillIncompleteTitle =>
      'Part of the history stayed here';

  @override
  String accountBackfillIncomplete(int count, String fields) {
    return 'Records that could not be sent: $count ($fields). They stayed on this device.';
  }

  @override
  String accountRetryRefused(int count) {
    return 'Send the refused records again: $count';
  }

  @override
  String accountRetryRefusedResult(int count) {
    return 'Put back in the queue: $count';
  }

  @override
  String get accountSyncNow => 'Sync now';

  @override
  String accountSyncNowResult(int pushed, int remaining) {
    return 'Sent: $pushed · Still queued: $remaining';
  }

  @override
  String get accountSyncNowFailed =>
      'The account could not be reached. The queue is kept and will go later.';

  @override
  String get accountSyncOnTitle => 'Sync is on';

  @override
  String accountSyncCounts(int queued, int refused) {
    return 'Waiting to send: $queued · Refused: $refused';
  }

  @override
  String get accountSyncFailingTitle => 'The last exchange did not finish';

  @override
  String get accountSyncFailingBody =>
      'Something could not be sent or received. The app will try again — what is on this device is safe.';

  @override
  String get prayerLocationDevice => 'My location';

  @override
  String get prayerSourceLocalCalculation => 'Local calculation';
}
