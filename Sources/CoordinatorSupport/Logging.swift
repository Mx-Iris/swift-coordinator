import OSLog

/// The subsystem every module logs under. Each module sets its own name as the category.
package let loggingSubsystem = "com.MxIris.swift-coordinator"

let logger = Logger(subsystem: loggingSubsystem, category: "CoordinatorSupport")
