import Foundation

public enum Calculator {
    public enum Failure: String, Error {
        case invalid = "Rechnung unvollständig oder ungültig"
        case zero = "Division durch null ist nicht möglich"
        case range = "Zahl oder Ausdruck zu groß"
    }

    // Only claim a query if it looks like arithmetic, so names like 1Password stay searchable.
    public static func evaluate(_ query: String) -> Result<String, Failure>? {
        let input = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.contains(where: { $0.isNumber }),
              input.allSatisfy({ "0123456789.,+-−*/×÷^%()".contains($0) || $0.isWhitespace }),
              input.contains(where: { "+-−*/×÷^%()".contains($0) })
        else { return nil }
        guard input.count <= 256 else { return .failure(.range) }
        var parser = Parser(tokens: Array(input))
        do {
            var value = try parser.expression()
            guard parser.next == nil else { return .failure(.invalid) }
            return .success(NSDecimalString(&value, Locale(identifier: "de_DE")))
        } catch let error as Failure {
            return .failure(error)
        } catch {
            return .failure(.invalid)
        }
    }

    private struct Parser {
        let tokens: [Character]
        var position = 0

        var next: Character? {
            mutating get {
                while position < tokens.count && tokens[position].isWhitespace { position += 1 }
                return position < tokens.count ? tokens[position] : nil
            }
        }

        mutating func take(_ token: Character) -> Bool {
            guard next == token else { return false }
            position += 1
            return true
        }

        mutating func expression() throws -> Decimal {
            var value = try product()
            while true {
                if take("+") { value = try checked(value + product()) }
                else if take("-") || take("−") { value = try checked(value - product()) }
                else { return value }
            }
        }

        mutating func product() throws -> Decimal {
            var value = try signedPower()
            while true {
                if take("*") || take("×") { value = try checked(value * signedPower()) }
                else if take("/") || take("÷") {
                    let divisor = try signedPower()
                    guard divisor != 0 else { throw Failure.zero }
                    value = try checked(value / divisor)
                } else { return value }
            }
        }

        mutating func signedPower() throws -> Decimal {
            if take("-") || take("−") { return try -signedPower() }
            if take("+") { return try signedPower() }
            var value = try atom()
            if take("%") { value = try checked(value / 100) }
            if take("^") {
                let exponent = try signedPower()
                guard exponent >= -128, exponent <= 128 else { throw Failure.range }
                let power = NSDecimalNumber(decimal: exponent).intValue
                guard Decimal(power) == exponent else { throw Failure.invalid }
                if value == 0 && power < 0 { throw Failure.zero }
                var result: Decimal = 1
                for _ in 0..<abs(power) { result = try checked(result * value) }
                value = try checked(power < 0 ? 1 / result : result)
            }
            return value
        }

        mutating func atom() throws -> Decimal {
            if take("(") {
                let value = try expression()
                guard take(")") else { throw Failure.invalid }
                return value
            }
            guard next != nil else { throw Failure.invalid }
            let start = position
            while position < tokens.count && "0123456789.,".contains(tokens[position]) {
                position += 1
            }
            let literal = String(tokens[start..<position]).replacingOccurrences(of: ",", with: ".")
            guard literal.contains(where: { $0.isNumber }), literal.filter({ $0 == "." }).count <= 1
            else { throw Failure.invalid }
            guard literal.filter({ $0.isNumber }).count <= 38,
                  let number = Decimal(string: literal, locale: Locale(identifier: "en_US_POSIX"))
            else { throw Failure.range }
            return number
        }

        func checked(_ value: Decimal) throws -> Decimal {
            guard !value.isNaN else { throw Failure.range }
            return value
        }
    }
}
