//
//  AppLinkConfig.swift
//  PerSpaceLinkRouter
//
//  The app-links.json config file: parsing, validation, match order, writing,
//  and the matching shared by real routing and "Test a link". Foundation
//  only, so bin/check-app-link-rules can compile it without the app. Never
//  logs URLs or matched text.
//

import Foundation

/// What app-links.json holds: the custom rules, the list of rules in use in
/// match order, which of them are on, and the built-in rules whose window
/// check was changed. Built-in rules stay in code (`AppLinkCatalog`); the
/// file names them only in `order`, `enabled`, and
/// `requiresWindowOnCurrentSpace`. A built-in rule that `order` leaves out
/// is not in use. It waits in the gallery.
struct AppLinkConfig: Equatable {

    /// Version 1 put every built-in rule in use whether `order` named it
    /// or not. Version 2 added the gallery: only the rules in `order` are
    /// in use. Version 3 added a rule's optional
    /// `requiresWindowOnCurrentSpace`. Version 4 added the top-level
    /// `requiresWindowOnCurrentSpace`, which changes it for built-in rules.
    /// The parser reads all four and the app writes 4.
    static let currentVersion = 4
    static let readableVersions = [1, 2, 3, 4]
    /// The first version whose rules may set `requiresWindowOnCurrentSpace`.
    static let requiresWindowOnCurrentSpaceVersion = 3
    /// The first version with the top-level `requiresWindowOnCurrentSpace`.
    static let builtInWindowCheckVersion = 4

    /// Rule ids in match order. May name ids that no longer exist.
    var order: [String]
    /// Ids of the rules that are on.
    var enabled: [String]
    /// Custom rules, in file order. Their `isEnabled` is not used; `enabled`
    /// is the only record of which rules are on.
    var customRules: [AppLinkRule]
    /// Built-in rule ids whose `requiresWindowOnCurrentSpace` differs from
    /// the app's default, with the value set. A built-in rule not named
    /// here keeps the default in code, so a release can change it. Ignored
    /// for an id a custom rule takes, and for rules not in use.
    var builtInWindowChecks: [String: Bool]

    /// The config used before app-links.json exists: the seeded rules, with
    /// the enabled set kept in UserDefaults by earlier versions.
    static func fallback(enabledIdentifiers: Set<String>, seeded: [String] = AppLinkCatalog.seededIdentifiers) -> AppLinkConfig {
        let order = seeded
        return AppLinkConfig(order: order, enabled: order.filter { enabledIdentifiers.contains($0) }, customRules: [])
    }

    /// The config that describes a list of rules in match order, as the
    /// settings window holds them.
    init(rules: [AppLinkRule]) {
        order = rules.map(\.id)
        enabled = rules.filter(\.isEnabled).map(\.id)
        customRules = rules.filter { !AppLinkCatalog.isBuiltIn($0) }.map { rule in
            var rule = rule
            rule.isEnabled = false
            return rule
        }
        var checks: [String: Bool] = [:]
        for rule in rules where AppLinkCatalog.isBuiltIn(rule) {
            if let builtIn = AppLinkCatalog.rule(identifier: rule.id),
               builtIn.requiresWindowOnCurrentSpace != rule.requiresWindowOnCurrentSpace {
                checks[rule.id] = rule.requiresWindowOnCurrentSpace
            }
        }
        builtInWindowChecks = checks
    }

    init(order: [String], enabled: [String], customRules: [AppLinkRule], builtInWindowChecks: [String: Bool] = [:]) {
        self.order = order
        self.enabled = enabled
        self.customRules = customRules
        self.builtInWindowChecks = builtInWindowChecks
    }

    /// The rules in use, built-in and custom, in match order with
    /// `isEnabled` set.
    ///
    /// Ids in `order` come first. Unknown ids are skipped, and a repeated id
    /// counts only at its first place. Custom rules missing from `order`
    /// follow in file order. Built-in rules missing from it are left out.
    /// A custom rule with a built-in rule's id takes its place. A built-in
    /// rule named in `builtInWindowChecks` takes the window check set there.
    func resolvedRules(builtIns: [AppLinkRule] = AppLinkCatalog.rules) -> [AppLinkRule] {
        var byIdentifier: [String: AppLinkRule] = [:]
        for var rule in builtIns {
            if let check = builtInWindowChecks[rule.id] {
                rule.requiresWindowOnCurrentSpace = check
            }
            byIdentifier[rule.id] = rule
        }
        for rule in customRules.reversed() {
            byIdentifier[rule.id] = rule
        }
        let enabledSet = Set(enabled)
        var placed = Set<String>()
        var result: [AppLinkRule] = []
        func place(_ identifier: String) {
            guard !placed.contains(identifier), var rule = byIdentifier[identifier] else {
                return
            }
            placed.insert(identifier)
            rule.isEnabled = enabledSet.contains(identifier)
            result.append(rule)
        }
        order.forEach(place)
        customRules.map(\.id).forEach(place)
        return result
    }

    // MARK: - Identifiers

    /// Lowercase letters, digits, and hyphens, starting with a letter or digit.
    static func isValidIdentifier(_ identifier: String) -> Bool {
        guard let first = identifier.unicodeScalars.first, first != "-" else {
            return false
        }
        return identifier.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "-"
        }
    }

    /// An identifier made from a rule's name: "My App!" becomes "my-app".
    static func slug(from name: String) -> String {
        var slug = ""
        var pendingHyphen = false
        for scalar in name.lowercased().unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                if pendingHyphen && !slug.isEmpty {
                    slug += "-"
                }
                pendingHyphen = false
                slug.unicodeScalars.append(scalar)
            } else {
                pendingHyphen = true
            }
        }
        return slug.isEmpty ? "rule" : slug
    }

    /// `base`, or `base-2`, `base-3`... whichever is not taken.
    static func uniqueIdentifier(base: String, taken: Set<String>) -> String {
        if !taken.contains(base) {
            return base
        }
        var number = 2
        while taken.contains("\(base)-\(number)") {
            number += 1
        }
        return "\(base)-\(number)"
    }

}

// MARK: - Issues

/// One problem with app-links.json or with a rule being edited.
struct AppLinkConfigIssue: Equatable, CustomStringConvertible {

    /// Position in the file's `rules` array, when the issue is in a rule.
    var ruleIndex: Int?
    /// The rule's id, when it has a readable one.
    var ruleIdentifier: String?
    /// The key the issue is about, such as `pattern`.
    var field: String?
    var message: String

    init(ruleIndex: Int? = nil, ruleIdentifier: String? = nil, field: String? = nil, _ message: String) {
        self.ruleIndex = ruleIndex
        self.ruleIdentifier = ruleIdentifier
        self.field = field
        self.message = message
    }

    /// For example `rules[1] "my-rule", pattern: doesn't compile...`.
    var description: String {
        var location: [String] = []
        if let ruleIndex = ruleIndex {
            var rule = "rules[\(ruleIndex)]"
            if let identifier = ruleIdentifier, !identifier.isEmpty {
                rule += " \"\(identifier)\""
            }
            location.append(rule)
        }
        if let field = field {
            location.append(field)
        }
        return location.isEmpty ? message : location.joined(separator: ", ") + ": " + message
    }

}

struct AppLinkConfigError: Error, Equatable, CustomStringConvertible {
    var issues: [AppLinkConfigIssue]

    var description: String {
        return issues.map(\.description).joined(separator: "\n")
    }
}

// MARK: - Parsing and validation

enum AppLinkConfigParser {

    static let topLevelKeys: Set<String> = ["version", "order", "enabled", "requiresWindowOnCurrentSpace", "rules"]
    static let ruleKeys: Set<String> = ["id", "name", "bundleIdentifier", "pattern", "rewrite", "requiresWindowOnCurrentSpace"]

    /// Parses and validates app-links.json. Throws `AppLinkConfigError` with
    /// every issue found, not just the first.
    static func parse(_ data: Data) throws -> AppLinkConfig {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            // JSONSerialization puts the line and column in the debug description.
            let detail = (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String
            throw AppLinkConfigError(issues: [AppLinkConfigIssue("not valid JSON" + (detail.map { ": \($0)" } ?? ""))])
        }
        guard let root = object as? [String: Any] else {
            throw AppLinkConfigError(issues: [AppLinkConfigIssue("the top level must be an object")])
        }

        var issues: [AppLinkConfigIssue] = []

        for key in root.keys.sorted() where !topLevelKeys.contains(key) {
            issues.append(AppLinkConfigIssue(field: key, "unknown key; expected version, order, enabled, requiresWindowOnCurrentSpace, and rules"))
        }

        var version = AppLinkConfig.currentVersion
        switch root["version"] {
        case nil:
            issues.append(AppLinkConfigIssue(field: "version", "missing; set it to \(AppLinkConfig.currentVersion)"))
        case let number as NSNumber where !isBoolean(number):
            if let known = AppLinkConfig.readableVersions.first(where: { Double($0) == number.doubleValue }) {
                version = known
            } else {
                issues.append(AppLinkConfigIssue(field: "version", "\(number) is not a known version; this app writes version \(AppLinkConfig.currentVersion)"))
            }
        default:
            issues.append(AppLinkConfigIssue(field: "version", "must be the number \(AppLinkConfig.currentVersion)"))
        }

        var order = stringArray(root["order"], field: "order", issues: &issues)
        let enabled = stringArray(root["enabled"], field: "enabled", issues: &issues)

        var builtInWindowChecks: [String: Bool] = [:]
        switch root["requiresWindowOnCurrentSpace"] {
        case nil, is NSNull:
            break
        case _ where version < AppLinkConfig.builtInWindowCheckVersion:
            issues.append(AppLinkConfigIssue(field: "requiresWindowOnCurrentSpace", "needs version \(AppLinkConfig.builtInWindowCheckVersion) or later; set version to \(AppLinkConfig.currentVersion)"))
        case let dictionary as [String: Any]:
            for key in dictionary.keys.sorted() {
                if let number = dictionary[key] as? NSNumber, isBoolean(number) {
                    builtInWindowChecks[key] = number.boolValue
                } else {
                    issues.append(AppLinkConfigIssue(field: "requiresWindowOnCurrentSpace.\(key)", "must be true or false"))
                }
            }
        default:
            issues.append(AppLinkConfigIssue(field: "requiresWindowOnCurrentSpace", "must be an object of built-in rule ids to true or false"))
        }

        var customRules: [AppLinkRule] = []
        switch root["rules"] {
        case nil, is NSNull:
            break
        case let array as [Any]:
            var seen = Set<String>()
            for (index, element) in array.enumerated() {
                guard let dictionary = element as? [String: Any] else {
                    issues.append(AppLinkConfigIssue(ruleIndex: index, "must be an object"))
                    continue
                }
                if let rule = parseRule(dictionary, index: index, version: version, seen: &seen, issues: &issues) {
                    customRules.append(rule)
                }
            }
        default:
            issues.append(AppLinkConfigIssue(field: "rules", "must be an array of rule objects"))
        }

        if !issues.isEmpty {
            throw AppLinkConfigError(issues: issues)
        }
        if version == 1 {
            // Version 1 ran the five rules of its day whether `order` named
            // them or not, after everything else. Naming them keeps a list
            // written by that version as it was.
            let custom = customRules.map(\.id).filter { !order.contains($0) }
            let seeded = AppLinkCatalog.seededIdentifiers.filter { !order.contains($0) }
            order += custom + seeded
        }
        return AppLinkConfig(order: order, enabled: enabled, customRules: customRules, builtInWindowChecks: builtInWindowChecks)
    }

    private static func parseRule(_ dictionary: [String: Any], index: Int, version: Int, seen: inout Set<String>, issues: inout [AppLinkConfigIssue]) -> AppLinkRule? {
        let readableIdentifier = dictionary["id"] as? String
        let issueCount = issues.count
        func issue(_ field: String?, _ message: String) {
            issues.append(AppLinkConfigIssue(ruleIndex: index, ruleIdentifier: readableIdentifier, field: field, message))
        }

        for key in dictionary.keys.sorted() where !ruleKeys.contains(key) {
            issue(key, "unknown key; a rule has id, name, bundleIdentifier, pattern, rewrite, and requiresWindowOnCurrentSpace")
        }

        func requiredString(_ key: String) -> String? {
            switch dictionary[key] {
            case nil, is NSNull:
                issue(key, "missing")
                return nil
            case let value as String:
                return value
            default:
                issue(key, "must be a string")
                return nil
            }
        }

        let identifier = requiredString("id")
        let name = requiredString("name")
        let bundleIdentifier = requiredString("bundleIdentifier")
        let pattern = requiredString("pattern")
        var rewrite: String?
        switch dictionary["rewrite"] {
        case nil, is NSNull:
            rewrite = nil
        case let value as String:
            rewrite = value
        default:
            issue("rewrite", "must be a string, null, or left out")
        }
        var requiresWindowOnCurrentSpace = false
        switch dictionary["requiresWindowOnCurrentSpace"] {
        case nil, is NSNull:
            break
        case _ where version < AppLinkConfig.requiresWindowOnCurrentSpaceVersion:
            issue("requiresWindowOnCurrentSpace", "needs version \(AppLinkConfig.requiresWindowOnCurrentSpaceVersion) or later; set version to \(AppLinkConfig.currentVersion)")
        case let number as NSNumber where isBoolean(number):
            requiresWindowOnCurrentSpace = number.boolValue
        default:
            issue("requiresWindowOnCurrentSpace", "must be true, false, or left out")
        }

        if let identifier = identifier {
            for message in identifierProblems(identifier, taken: seen) {
                issue("id", message)
            }
            seen.insert(identifier)
        }

        if let name = name, let bundleIdentifier = bundleIdentifier, let pattern = pattern {
            let rule = AppLinkRule(id: identifier ?? "", name: name, bundleIdentifier: bundleIdentifier,
                                   pattern: pattern, rewriteTemplate: normalizedRewrite(rewrite), isEnabled: false,
                                   requiresWindowOnCurrentSpace: requiresWindowOnCurrentSpace)
            for problem in AppLinkRuleValidator.issues(for: rule) {
                issue(problem.field, problem.message)
            }
            return issues.count == issueCount ? rule : nil
        }
        return nil
    }

    /// Why `identifier` cannot name a custom rule in the file, if it can't.
    /// A built-in rule's id is allowed: that rule replaces the built-in one.
    static func identifierProblems(_ identifier: String, taken: Set<String>) -> [String] {
        if identifier.isEmpty {
            return ["must not be empty"]
        }
        var problems: [String] = []
        if !AppLinkConfig.isValidIdentifier(identifier) {
            problems.append("\"\(identifier)\" may only use lowercase letters, digits, and hyphens, and must not start with a hyphen")
        }
        if taken.contains(identifier) {
            problems.append("\"\(identifier)\" is used by an earlier rule; ids must be unique")
        }
        return problems
    }

    /// An empty rewrite means the same as none: pass the link through.
    static func normalizedRewrite(_ rewrite: String?) -> String? {
        guard let rewrite = rewrite, !rewrite.isEmpty else {
            return nil
        }
        return rewrite
    }

    private static func stringArray(_ value: Any?, field: String, issues: inout [AppLinkConfigIssue]) -> [String] {
        switch value {
        case nil, is NSNull:
            return []
        case let array as [Any]:
            var strings: [String] = []
            for (index, element) in array.enumerated() {
                if let string = element as? String {
                    strings.append(string)
                } else {
                    issues.append(AppLinkConfigIssue(field: "\(field)[\(index)]", "must be a rule id string"))
                }
            }
            return strings
        default:
            issues.append(AppLinkConfigIssue(field: field, "must be an array of rule id strings"))
            return []
        }
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

}

/// Checks a rule's fields other than its id. Used for the file and for the
/// rule being edited in the settings window.
enum AppLinkRuleValidator {

    static func issues(for rule: AppLinkRule) -> [AppLinkConfigIssue] {
        var issues: [AppLinkConfigIssue] = []
        if rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(AppLinkConfigIssue(field: "name", "must not be empty"))
        }
        if rule.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(AppLinkConfigIssue(field: "bundleIdentifier", "must not be empty; choose the app the links open in"))
        }
        if rule.pattern.isEmpty {
            issues.append(AppLinkConfigIssue(field: "pattern", "must not be empty"))
            return issues
        }
        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive])
        } catch {
            issues.append(AppLinkConfigIssue(field: "pattern", "is not a valid regular expression; check for unbalanced parentheses or brackets, and escape literal characters such as . ? + with \\"))
            return issues
        }
        if let template = rule.rewriteTemplate {
            let groups = regex.numberOfCaptureGroups
            let missing = referencedGroups(in: template).filter { $0 > groups }
            if !missing.isEmpty {
                let names = missing.map { "$\($0)" }.joined(separator: ", ")
                let available = groups == 0 ? "the pattern has no capture groups" : "the pattern has \(groups) capture group\(groups == 1 ? "" : "s") ($1\(groups > 1 ? "...$\(groups)" : ""))"
                issues.append(AppLinkConfigIssue(field: "rewrite", "uses \(names), but \(available)"))
            }
        }
        return issues
    }

    /// The group numbers a rewrite template refers to, in order, without
    /// repeats. Follows `AppLinkRule.expand`: `\` escapes the next character
    /// and `$` takes one digit.
    static func referencedGroups(in template: String) -> [Int] {
        var groups: [Int] = []
        var characters = template.makeIterator()
        while let character = characters.next() {
            switch character {
            case "\\":
                _ = characters.next()
            case "$":
                if let next = characters.next(), let index = next.wholeNumberValue, !groups.contains(index) {
                    groups.append(index)
                }
            default:
                break
            }
        }
        return groups
    }

}

// MARK: - Writing

enum AppLinkConfigSerializer {

    /// Pretty-printed JSON with a fixed key order (version, order, enabled,
    /// requiresWindowOnCurrentSpace, rules; and id, name, bundleIdentifier,
    /// pattern, rewrite, requiresWindowOnCurrentSpace in each rule), so
    /// diffs of the file stay small. The top-level
    /// requiresWindowOnCurrentSpace is left out when empty, and its ids are
    /// sorted. A rule with no rewrite leaves the key out, and so does one
    /// that doesn't require a window. Ends with a newline.
    static func data(for config: AppLinkConfig) -> Data {
        var lines: [String] = ["{"]
        lines.append("  \"version\": \(AppLinkConfig.currentVersion),")
        lines.append("  \"order\": \(inlineArray(config.order)),")
        lines.append("  \"enabled\": \(inlineArray(config.enabled)),")
        if !config.builtInWindowChecks.isEmpty {
            let entries = config.builtInWindowChecks.keys.sorted().map { key in
                "\(quoted(key)): \(config.builtInWindowChecks[key]! ? "true" : "false")"
            }
            lines.append("  \"requiresWindowOnCurrentSpace\": {" + entries.joined(separator: ", ") + "},")
        }
        if config.customRules.isEmpty {
            lines.append("  \"rules\": []")
        } else {
            lines.append("  \"rules\": [")
            for (index, rule) in config.customRules.enumerated() {
                var fields = [
                    ("id", quoted(rule.id)),
                    ("name", quoted(rule.name)),
                    ("bundleIdentifier", quoted(rule.bundleIdentifier)),
                    ("pattern", quoted(rule.pattern)),
                ]
                if let rewrite = rule.rewriteTemplate {
                    fields.append(("rewrite", quoted(rewrite)))
                }
                if rule.requiresWindowOnCurrentSpace {
                    fields.append(("requiresWindowOnCurrentSpace", "true"))
                }
                lines.append("    {")
                for (fieldIndex, field) in fields.enumerated() {
                    let comma = fieldIndex == fields.count - 1 ? "" : ","
                    lines.append("      \(quoted(field.0)): \(field.1)\(comma)")
                }
                lines.append("    }" + (index == config.customRules.count - 1 ? "" : ","))
            }
            lines.append("  ]")
        }
        lines.append("}")
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private static func inlineArray(_ strings: [String]) -> String {
        return "[" + strings.map(quoted).joined(separator: ", ") + "]"
    }

    /// A JSON string literal. Slashes are left alone so URLs stay readable.
    static func quoted(_ string: String) -> String {
        var result = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case _ where scalar.value < 0x20:
                result += String(format: "\\u%04x", scalar.value)
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

}

// MARK: - Matching

/// Where a link goes.
enum AppLinkMatch: Equatable {
    /// The first enabled, installed rule that matches, and the URL the app
    /// receives. A rule that requires a window on the current Space counts
    /// only when the app has one.
    case app(AppLinkRule, URL)
    /// No enabled, installed rule matches. `unavailable` is the first rule
    /// that would match but is off or whose app is not installed, when
    /// asked for.
    case browser(unavailable: AppLinkRule?)
}

enum AppLinkMatcher {

    /// The routing decision for a link. Real routing and "Test a link" both
    /// call this; routing also passes the apps to skip (the link's sender
    /// and the frontmost app), and handles the Option key itself.
    ///
    /// - Parameters:
    ///   - rules: every rule in match order, with `isEnabled` set.
    ///   - isInstalled: whether a rule's app is on this Mac.
    ///   - skippingBundleIdentifiers: rules for these apps are passed over.
    ///   - hasWindowOnCurrentSpace: whether a rule's app has a window on the
    ///     current Space. Asked only for a matching, installed rule that sets
    ///     `requiresWindowOnCurrentSpace`; when it says no, the rule is passed
    ///     over like one whose app is not installed. "Test a link" leaves it
    ///     out, so it reports the rule as if the window were there.
    ///   - reportUnavailable: also find the first matching rule that is off
    ///     or not installed, for explaining why a link goes to the browser.
    static func match(_ urlString: String, rules: [AppLinkRule], isInstalled: (AppLinkRule) -> Bool,
                      skippingBundleIdentifiers: Set<String> = [],
                      hasWindowOnCurrentSpace: (AppLinkRule) -> Bool = { _ in true },
                      reportUnavailable: Bool = false) -> AppLinkMatch {
        var unavailable: AppLinkRule?
        for rule in rules {
            if rule.isEnabled {
                if skippingBundleIdentifiers.contains(rule.bundleIdentifier) {
                    continue
                }
                guard let url = rule.destinationURL(for: urlString) else {
                    continue
                }
                if isInstalled(rule) {
                    if rule.requiresWindowOnCurrentSpace && !hasWindowOnCurrentSpace(rule) {
                        continue
                    }
                    return .app(rule, url)
                }
                if reportUnavailable && unavailable == nil {
                    unavailable = rule
                }
            } else if reportUnavailable && unavailable == nil && rule.destinationURL(for: urlString) != nil {
                unavailable = rule
            }
        }
        return .browser(unavailable: unavailable)
    }

}

extension AppLinkRule {

    /// Whether the pattern matches, whatever the rewrite makes of it. A rule
    /// can match and still have no destination when its rewrite does not
    /// produce a valid URL.
    func patternMatches(_ urlString: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return false
        }
        return regex.firstMatch(in: urlString, options: [], range: NSRange(urlString.startIndex..., in: urlString)) != nil
    }

}
