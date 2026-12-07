import Foundation
import os
import Utils

public struct DetectionRequest: Equatable {
    public let trigger: CorrectionTrigger
    public let word: String
    public let boundary: String
    public let sequence: UInt64
    public let editGeneration: UInt64
    public let correctionEpoch: UInt64
    public let context: InputContextSnapshot
    /// Words still on screen right before `word`, typed in the same uninterrupted run.
    public let precedingRun: [RunToken]

    public init(
        trigger: CorrectionTrigger,
        word: String,
        boundary: String,
        sequence: UInt64,
        editGeneration: UInt64,
        correctionEpoch: UInt64,
        context: InputContextSnapshot,
        precedingRun: [RunToken] = []
    ) {
        self.trigger = trigger
        self.word = word
        self.boundary = boundary
        self.sequence = sequence
        self.editGeneration = editGeneration
        self.correctionEpoch = correctionEpoch
        self.context = context
        self.precedingRun = precedingRun
    }
}

public final class InputEngine {
    public typealias ExactDetection = (DetectionRequest) -> DetectionResult?
    public typealias CorrectionEmission = (CorrectionPlan) -> Bool
    public typealias SelectedTextRequest = (pid_t, UInt64, @escaping (String?) -> Void) -> Void
    /// Test seam replacing the pasteboard-based selected-text correction.
    public typealias SelectionEmission = (_ trigger: CorrectionTrigger, _ selectedText: String, _ convertedText: String) -> Void

    public var onFocusMayChange: ((pid_t, UInt64) -> Void)?

    private let inputQueue = DispatchQueue(label: "com.switchfix.input-engine", qos: .userInteractive)
    private let detectionQueue = DispatchQueue(label: "com.switchfix.detection", qos: .userInitiated)
    private let correctionQueue = DispatchQueue(label: "com.switchfix.correction", qos: .userInteractive)
    private let selectionQueue = DispatchQueue(label: "com.switchfix.selection", qos: .userInitiated)
    private let captureState: CaptureStateStore
    private var stateMachine: InputStateMachine
    private let detector: LayoutDetector
    private let corrector: TextCorrector
    private let customDetection: ExactDetection?
    private let customEmission: CorrectionEmission?
    private let selectedTextRequest: SelectedTextRequest?
    private let customSelectionEmission: SelectionEmission?
    private let detectionConfiguration = OSAllocatedUnfairLock(initialState: DetectionConfiguration())
    private var correctionEpoch: UInt64
    private var latestProcessedSequence: UInt64 = 0
    private var maximumQueueDepth = 0
    private let logger = SwitchFixLog.engine

    public init(
        captureState: CaptureStateStore,
        initialContext: InputContextSnapshot,
        preferences: InputPreferencesSnapshot,
        detector: LayoutDetector = LayoutDetector(),
        corrector: TextCorrector = TextCorrector(),
        exactDetection: ExactDetection? = nil,
        correctionEmission: CorrectionEmission? = nil,
        selectedTextRequest: SelectedTextRequest? = nil,
        selectionEmission: SelectionEmission? = nil
    ) {
        self.captureState = captureState
        self.stateMachine = InputStateMachine(context: initialContext, preferences: preferences)
        self.detector = detector
        self.corrector = corrector
        self.customDetection = exactDetection
        self.customEmission = correctionEmission
        self.selectedTextRequest = selectedTextRequest
        self.customSelectionEmission = selectionEmission
        correctionEpoch = captureState.updateCorrectionEnabled(preferences.isEnabled)
    }

    public func enqueue(_ input: CapturedInput) {
        guard input.sourceUserData != switchFixEventMarker else { return }
        switch captureState.reserveEnqueue(for: input) {
        case .drop:
            return
        case .enqueue(let reservedInput):
            let depth = captureState.snapshot().pendingInputCount
            inputQueue.async { [weak self] in
                guard let self else { return }
                defer { self.captureState.completeEnqueue() }
                self.maximumQueueDepth = max(self.maximumQueueDepth, depth)
                self.process(reservedInput)
            }
        }
    }

    public func updateContext(_ context: InputContextSnapshot) {
        inputQueue.async { [weak self] in
            _ = self?.stateMachine.updateContext(context)
            self?.resetDetectorState()
        }
    }

    public func updatePreferences(_ preferences: InputPreferencesSnapshot) {
        let correctionEpoch = captureState.updateCorrectionEnabled(preferences.isEnabled)
        inputQueue.async { [weak self] in
            guard let self else { return }
            self.correctionEpoch = correctionEpoch
            if !self.stateMachine.updatePreferences(preferences).isEmpty {
                self.resetDetectorState()
            }
        }
    }

    public func updateAccessAllowed(_ allowed: Bool) {
        let epoch = captureState.updateAccessAllowed(allowed)
        inputQueue.async { [weak self] in
            guard let self else { return }
            self.correctionEpoch = epoch
            self.stateMachine.invalidateUntilBoundary()
            self.resetDetectorState()
        }
        if !allowed {
            correctionQueue.async { [weak self] in self?.corrector.clearUndo() }
        }
    }

    public func updatePersonalExceptions(_ policy: PersonalExceptionsPolicy, epoch: UInt64) {
        inputQueue.async { [weak self] in
            guard let self else { return }
            self.correctionEpoch = epoch
            self.stateMachine.resetForConfigurationChange()
            self.detectionConfiguration.withLock { value in
                value.personalExceptions = policy
            }
            self.resetDetectorState()
        }
    }

    public func updatePersonalExceptions(_ policy: PersonalExceptionsPolicy) {
        let epoch = captureState.invalidateCorrectionConfiguration()
        updatePersonalExceptions(policy, epoch: epoch)
    }

    public func handleGeneratedLayoutContext(_ context: InputContextSnapshot) {
        let generation = captureState.snapshot().editGeneration
        inputQueue.async { [weak self] in
            _ = self?.stateMachine.updateContext(context)
            self?.resetDetectorState()
        }
        correctionQueue.async { [weak self] in
            self?.corrector.rebaseUndoContext(context, editGeneration: generation)
        }
    }

    public func handleLayoutChange(
        from oldLayout: Layout,
        to newLayout: Layout,
        context: InputContextSnapshot,
        fromVariant: UkrainianKeyboardVariant,
        toVariant: UkrainianKeyboardVariant
    ) {
        inputQueue.async { [weak self] in
            guard let self else { return }
            let bufferedWord = self.stateMachine.currentBuffer
            let preferences = self.stateMachine.preferences
            _ = self.stateMachine.updateContext(context)
            self.resetDetectorState()
            guard preferences.isEnabled,
                  preferences.correctionMode == .layoutSwitch,
                  context.appAllowed,
                  context.secureFocus == .notSecure,
                  oldLayout != newLayout else {
                return
            }

            // Non-Latin ↔ non-Latin conversion (Ukrainian ↔ Russian, Hebrew ↔ Cyrillic) is not supported.
            guard !(oldLayout.isNonLatin && newLayout.isNonLatin) else {
                return
            }

            let latest = self.captureState.snapshot()
            let requestCorrectionEpoch = self.correctionEpoch
            let applyBufferedCorrection = {
                guard self.latestProcessedSequence == latest.latestPhysicalSequence,
                      !bufferedWord.isEmpty,
                      bufferedWord.count <= 64 else { return }
                let converted = LayoutMapper.convert(
                    bufferedWord,
                    from: oldLayout,
                    to: newLayout,
                    ukrainianFromVariant: fromVariant,
                    ukrainianToVariant: toVariant
                )
                guard converted != bufferedWord else { return }
                let result = DetectionResult(
                    sourceLayout: oldLayout,
                    targetLayout: newLayout,
                    convertedWord: converted,
                    originalWord: bufferedWord,
                    shouldSwitchLayout: false
                )
                self.prepareCorrection(
                    result: result,
                    request: DetectionRequest(
                        trigger: .layoutSwitch,
                        word: bufferedWord,
                        boundary: "",
                        sequence: latest.latestPhysicalSequence,
                        editGeneration: latest.editGeneration,
                        correctionEpoch: requestCorrectionEpoch,
                        context: context
                    )
                )
            }

            guard let selectedTextRequest = self.selectedTextRequest else {
                applyBufferedCorrection()
                return
            }
            self.selectionQueue.async {
                selectedTextRequest(context.frontmostPID, context.epoch) { [weak self] selectedText in
                    guard let self else { return }
                    self.inputQueue.async {
                        let current = self.captureState.snapshot()
                        guard current.latestPhysicalSequence == latest.latestPhysicalSequence,
                              current.editGeneration == latest.editGeneration,
                              current.correctionEpoch == requestCorrectionEpoch,
                              current.context == context else {
                            return
                        }
                        if let selectedText, !selectedText.isEmpty {
                            guard ScriptAnalyzer.containsScript(for: oldLayout, in: selectedText) else {
                                return
                            }
                            let converted = LayoutMapper.convert(
                                selectedText,
                                from: oldLayout,
                                to: newLayout,
                                ukrainianFromVariant: fromVariant,
                                ukrainianToVariant: toVariant
                            )
                            guard converted != selectedText else { return }
                            self.emitSelectionCorrection(
                                trigger: .layoutSwitch,
                                selectedText: selectedText,
                                convertedText: converted,
                                targetLayout: newLayout,
                                shouldSwitchLayout: false,
                                originalLayout: oldLayout,
                                sequence: latest.latestPhysicalSequence,
                                context: context,
                                editGeneration: latest.editGeneration,
                                correctionEpoch: requestCorrectionEpoch
                            )
                        } else {
                            applyBufferedCorrection()
                        }
                    }
                }
            }
        }
    }

    public func updateDetectionConfiguration(
        allowedLayouts: Set<Layout>,
        preferredCyrillicLayout: Layout? = nil,
        lastNonLatinLayout: Layout? = nil,
        activeSourceSupportedLayouts: Set<Layout> = [.english],
        ukrainianFromVariant: UkrainianKeyboardVariant,
        ukrainianToVariant: UkrainianKeyboardVariant
    ) {
        let epoch = captureState.invalidateCorrectionConfiguration()
        inputQueue.async { [weak self] in
            guard let self else { return }
            self.correctionEpoch = epoch
            self.detectionConfiguration.withLock { value in
                value.allowedLayouts = allowedLayouts
                value.preferredCyrillicLayout = preferredCyrillicLayout
                value.lastNonLatinLayout = lastNonLatinLayout
                value.activeSourceSupportedLayouts = activeSourceSupportedLayouts
                value.ukrainianFromVariant = ukrainianFromVariant
                value.ukrainianToVariant = ukrainianToVariant
            }
            self.resetDetectorState()
        }
    }

    public func drain(completion: @escaping () -> Void) {
        inputQueue.async { completion() }
    }

    /// Drain all pipeline queues in order: inputQueue -> detectionQueue -> inputQueue -> correctionQueue -> detectionQueue.
    /// This guarantees that any in-flight inputs, detection, and correction preparation/execution have settled.
    public func drainPipeline(completion: @escaping () -> Void) {
        inputQueue.async { [weak self] in
            guard let self else { completion(); return }
            self.detectionQueue.async { [weak self] in
                guard let self else { completion(); return }
                self.inputQueue.async { [weak self] in
                    guard let self else { completion(); return }
                    self.correctionQueue.async {
                        self.detectionQueue.async { completion() }
                    }
                }
            }
        }
    }

    public func inspectState(
        completion: @escaping (_ buffer: String, _ invalidUntilBoundary: Bool, _ sequence: UInt64) -> Void
    ) {
        inputQueue.async { [weak self] in
            guard let self else { return }
            completion(
                self.stateMachine.currentBuffer,
                self.stateMachine.isInvalidUntilBoundary,
                self.latestProcessedSequence
            )
        }
    }

    private func process(_ input: CapturedInput) {
        latestProcessedSequence = input.sequence
        logger.debug("input seq=\(input.sequence) keyCode=\(input.keyCode) autorepeat=\(input.isAutorepeat) srcPid=\(input.sourcePID)")

        if input.kind.recordsUserEdit {
            correctionQueue.async { [weak self] in
                self?.corrector.noteUserEdit(generation: input.editGeneration)
            }
        }

        let liveContext = captureState.snapshot().context
        guard input.context == liveContext else {
            _ = stateMachine.updateContext(liveContext)
            // The dropped event may have reached the app; don't let a partial
            // word buffer up and get "corrected" with a wrong delete count.
            stateMachine.invalidateUntilBoundary()
            resetDetectorState()
            logger.debug("buffer invalidated reason=stale-capture-context capturedEpoch=\(input.context.epoch) liveEpoch=\(liveContext.epoch)")
            return
        }

        if input.kind.invalidatesCaptureContext,
           input.context.epoch >= stateMachine.context.epoch {
            _ = stateMachine.updateContext(input.context)
            onFocusMayChange?(input.context.frontmostPID, input.context.epoch)
        }

        for command in stateMachine.consume(input) {
            handle(command)
        }
    }

    private func handle(_ command: InputStateCommand) {
        switch command {
        case .append(let text):
            logger.debug("buffer appended chars=\(text.count) bufferLength=\(self.stateMachine.currentBuffer.count)")
        case .deleteLast:
            logger.debug("buffer deleted last character length=\(self.stateMachine.currentBuffer.count)")
        case .invalidate(let reason):
            resetDetectorState()
            logger.debug("buffer invalidated reason=\(String(describing: reason))")
        case .flush(let word, let boundary, let sequence, let context):
            logger.notice("word flushed length=\(word.count) boundaryLength=\(boundary.count) seq=\(sequence) layout=\(context.layout.rawValue)")
            let latest = captureState.snapshot()
            let request = assembleDetectionRequest(
                trigger: .automaticBoundary,
                word: word,
                boundary: boundary,
                sequence: sequence,
                editGeneration: latest.editGeneration,
                correctionEpoch: correctionEpoch,
                context: context,
                run: stateMachine.run
            )
            runDetection(request)
        case .untrackedWordHeld(let length):
            logger.debug("untracked word held length=\(length) until neighboring layout evidence")
        case .requestManualCorrection(let word, let sequence, let context):
            logger.notice("hotkey correction requested hasWord=\(word != nil) seq=\(sequence)")
            requestManualCorrection(word: word, sequence: sequence, context: context)
        case .requestRevert(let word, let sequence, let context):
            logger.notice("revert hotkey pressed hasWord=\(word != nil) seq=\(sequence)")
            correctionQueue.async { [weak self] in
                guard let self else { return }
                if !self.corrector.undo(
                    sequence: sequence,
                    context: context,
                    latestCaptureState: self.captureState.snapshot
                ) {
                    self.inputQueue.async {
                        self.requestManualCorrection(word: word, sequence: sequence, context: context)
                    }
                }
            }
        case .nativeUndo:
            correctionQueue.async { [weak self] in
                self?.corrector.clearUndo()
            }
            resetDetectorState()
        }
    }

    private func runDetection(_ request: DetectionRequest) {
        detectionQueue.async { [weak self] in
            guard let self else { return }
            let startedAt = DispatchTime.now().uptimeNanoseconds
            let result: DetectionResult?
            var commitJournal: (() -> Void)?
            if let customDetection = self.customDetection {
                let configuration = self.detectionConfiguration.withLock { $0 }
                if request.trigger == .automaticBoundary && configuration.personalExceptions.matches(rawToken: request.word) {
                    result = nil
                } else if let rawResult = customDetection(request) {
                    if request.trigger == .automaticBoundary && configuration.personalExceptions.matches(rawToken: rawResult.originalWord) {
                        result = nil
                    } else if request.trigger == .automaticBoundary && request.precedingRun.contains(where: { configuration.personalExceptions.matches(rawToken: $0.text) }) && rawResult.originalWord != request.word {
                        result = nil
                    } else {
                        result = rawResult
                    }
                } else {
                    result = nil
                }
            } else {
                let configuration = self.detectionConfiguration.withLock { $0 }
                let staged = self.detector.stageJournalCorrection {
                    evaluateDetection(
                        detector: self.detector,
                        request: request,
                        configuration: configuration
                    )
                }
                result = staged.0
                commitJournal = staged.1
            }
            let duration = DispatchTime.now().uptimeNanoseconds &- startedAt
            if let result {
                SwitchFixLog.detector.notice(
                    "correction detected source=\(result.sourceLayout.rawValue) target=\(result.targetLayout.rawValue) switch=\(result.shouldSwitchLayout) chars=\(result.originalWord.count) ms=\(Double(duration) / 1_000_000.0)"
                )
            } else {
                SwitchFixLog.detector.info(
                    "no correction detected chars=\(request.word.count) ms=\(Double(duration) / 1_000_000.0)"
                )
            }
            guard let result else { return }
            let confirmation = commitJournal
            self.inputQueue.async {
                self.prepareCorrection(result: result, request: request, commitJournal: confirmation)
            }
        }
    }

    private func prepareCorrection(result: DetectionResult, request: DetectionRequest, commitJournal: (() -> Void)? = nil) {
        let latest = captureState.snapshot()
        let cancelReason: String?
        let plannedEdit = planCorrectionEdit(result: result, boundary: request.boundary)

        if latest.latestPhysicalSequence != request.sequence {
            cancelReason = "sequence-drift"
        } else if latest.editGeneration != request.editGeneration {
            cancelReason = "edit-generation-changed"
        } else if latest.correctionEpoch != request.correctionEpoch {
            cancelReason = "correction-epoch-changed"
        } else if latest.context != request.context {
            cancelReason = "context-changed"
        } else if latest.context.secureFocus != .notSecure {
            cancelReason = "secure-focus"
        } else if !latest.context.appAllowed {
            cancelReason = "app-not-allowed"
        } else if !latest.correctionAllowed {
            cancelReason = "correction-disallowed"
        } else if case .failure(let rejection) = plannedEdit {
            cancelReason = rejection.rawValue
        } else {
            cancelReason = nil
        }
        guard cancelReason == nil, case .success(let edit) = plannedEdit else {
            logger.debug("correction cancelled reason=\(cancelReason ?? "none") chars=\(result.originalWord.count)")
            return
        }

        let boundary = request.boundary
        let deleteCount = edit.deleteCount
        let replacementText = edit.replacementText
        logger.notice(
            "correction planned chars=\(result.originalWord.count) replacementChars=\(result.convertedWord.count) deletes=\(deleteCount) pid=\(request.context.frontmostPID) layoutSwitch=\(result.shouldSwitchLayout ? result.targetLayout.rawValue : "none")"
        )
        let plan = CorrectionPlan(
            trigger: request.trigger,
            boundarySequence: request.sequence,
            contextEpoch: request.context.epoch,
            targetPID: request.context.frontmostPID,
            editGeneration: request.editGeneration,
            correctionEpoch: request.correctionEpoch,
            deleteCount: deleteCount,
            replacementText: replacementText,
            originalText: result.originalWord,
            correctedText: result.convertedWord,
            boundaryText: boundary,
            originalLayout: result.sourceLayout,
            targetLayout: edit.switchTarget
        )

        correctionQueue.async { [weak self] in
            guard let self else { return }
            guard plan.isEligible(using: self.captureState.snapshot()) else {
                SwitchFixLog.corrector.debug("emission skipped: state changed before apply chars=\(plan.originalText.count)")
                return
            }
            let emitted: Bool
            if let customEmission = self.customEmission {
                emitted = customEmission(plan)
            } else {
                emitted = self.corrector.apply(plan, latestCaptureState: self.captureState.snapshot)
            }
            if emitted, let commitJournal {
                self.detectionQueue.async { commitJournal() }
            }
        }
    }

    private func requestManualCorrection(
        word: String?,
        sequence: UInt64,
        context: InputContextSnapshot
    ) {
        guard context.secureFocus == .notSecure, context.appAllowed else { return }
        let latest = captureState.snapshot()
        let generation = latest.editGeneration
        let requestCorrectionEpoch = correctionEpoch
        guard let selectedTextRequest else {
            if let word {
                runDetection(DetectionRequest(
                    trigger: .hotkey,
                    word: word,
                    boundary: "",
                    sequence: sequence,
                    editGeneration: generation,
                    correctionEpoch: requestCorrectionEpoch,
                    context: context
                ))
            }
            return
        }

        selectionQueue.async { [weak self] in
            selectedTextRequest(context.frontmostPID, context.epoch) { [weak self] selectedText in
                guard let self else { return }
                self.inputQueue.async {
                let latest = self.captureState.snapshot()
                guard latest.latestPhysicalSequence == sequence,
                      latest.editGeneration == generation,
                      latest.correctionEpoch == requestCorrectionEpoch,
                      latest.context == context else {
                    return
                }

                let configuration = self.detectionConfiguration.withLock { $0 }
                // The non-Latin layout used last is tried first, so Hebrew is not shadowed by Cyrillic.
                let selectionAlternatives = LayoutMapper.convertToAlternatives(
                    selectedText ?? "",
                    from: context.layout,
                    ukrainianFromVariant: configuration.ukrainianFromVariant,
                    ukrainianToVariant: configuration.ukrainianToVariant
                )
                let orderedAlternatives = selectionAlternatives.filter { $0.0 == configuration.lastNonLatinLayout }
                    + selectionAlternatives.filter { $0.0 != configuration.lastNonLatinLayout }
                if let selectedText, !selectedText.isEmpty,
                   let (targetLayout, converted) = orderedAlternatives.first(where: { target, _ in
                    LayoutMapper.isEligibleTarget(
                        target,
                        source: context.layout,
                        allowed: configuration.allowedLayouts,
                        current: context.layout,
                        activeSourceSupported: configuration.activeSourceSupportedLayouts,
                        preferredCyrillic: configuration.preferredCyrillicLayout
                    )
                   }),
                   converted != selectedText {
                    self.emitSelectionCorrection(
                        trigger: .hotkey,
                        selectedText: selectedText,
                        convertedText: converted,
                        targetLayout: targetLayout,
                        shouldSwitchLayout: true,
                        originalLayout: context.layout,
                        sequence: sequence,
                        context: context,
                        editGeneration: generation,
                        correctionEpoch: requestCorrectionEpoch
                    )
                } else if let word {
                    self.runDetection(DetectionRequest(
                        trigger: .hotkey,
                        word: word,
                        boundary: "",
                        sequence: sequence,
                        editGeneration: generation,
                        correctionEpoch: requestCorrectionEpoch,
                        context: context
                    ))
                }
                }
            }
        }
    }

    private func emitSelectionCorrection(
        trigger: CorrectionTrigger,
        selectedText: String,
        convertedText: String,
        targetLayout: Layout,
        shouldSwitchLayout: Bool,
        originalLayout: Layout,
        sequence: UInt64,
        context: InputContextSnapshot,
        editGeneration: UInt64,
        correctionEpoch: UInt64
    ) {
        if let customSelectionEmission {
            customSelectionEmission(trigger, selectedText, convertedText)
            return
        }
        corrector.performSelectionCorrection(
            trigger: trigger,
            selectedText: selectedText,
            convertedText: convertedText,
            targetLayout: targetLayout,
            shouldSwitchLayout: shouldSwitchLayout,
            originalLayout: originalLayout,
            sequence: sequence,
            context: context,
            editGeneration: editGeneration,
            correctionEpoch: correctionEpoch,
            latestCaptureState: captureState.snapshot
        )
    }

    private func resetDetectorState() {
        detectionQueue.async { [weak self] in
            self?.detector.reset()
        }
    }
}

private extension CapturedInput.Kind {
    var invalidatesCaptureContext: Bool {
        switch self {
        case .navigation, .focusMayChange:
            return true
        default:
            return false
        }
    }

    var recordsUserEdit: Bool {
        switch self {
        case .character, .boundary, .delete, .navigation, .focusMayChange, .undo:
            return true
        default:
            return false
        }
    }
}
