#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import OSLog
import CoordinatorSupport

let logger = Logger(subsystem: loggingSubsystem, category: "AppKitCoordinator")

#endif
