// AxisCore local fallback implementation for Linux

import Foundation

/// Represents keyboard keys.
public enum KeyboardKey: String, Sendable, Hashable, Codable, CaseIterable {
    // Letters
    case a, b, c, d, e, f, g, h, i, j, k, l, m
    case n, o, p, q, r, s, t, u, v, w, x, y, z

    // Numbers
    case zero = "0", one = "1", two = "2", three = "3", four = "4"
    case five = "5", six = "6", seven = "7", eight = "8", nine = "9"

    // Arrow keys
    case upArrow, downArrow, leftArrow, rightArrow

    // Modifiers
    case shift, control, option, command
    case leftShift, rightShift
    case leftControl, rightControl
    case leftOption, rightOption
    case leftCommand, rightCommand

    // Function keys
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12

    // Special keys
    case space, `return`, tab, delete, backspace, escape
    case home, end, pageUp, pageDown
    case capsLock, numLock, scrollLock

    public var identifier: String {
        "key_\(keyCode)"
    }

    private var keyCode: Int {
        switch self {
        case .a: return 0
        case .b: return 11
        case .c: return 8
        case .d: return 2
        case .e: return 14
        case .f: return 3
        case .g: return 5
        case .h: return 4
        case .i: return 34
        case .j: return 38
        case .k: return 40
        case .l: return 37
        case .m: return 46
        case .n: return 45
        case .o: return 31
        case .p: return 35
        case .q: return 12
        case .r: return 15
        case .s: return 1
        case .t: return 17
        case .u: return 32
        case .v: return 9
        case .w: return 13
        case .x: return 7
        case .y: return 16
        case .z: return 6
        case .zero: return 29
        case .one: return 18
        case .two: return 19
        case .three: return 20
        case .four: return 21
        case .five: return 23
        case .six: return 22
        case .seven: return 26
        case .eight: return 28
        case .nine: return 25
        case .upArrow: return 126
        case .downArrow: return 125
        case .leftArrow: return 123
        case .rightArrow: return 124
        case .shift, .leftShift: return 56
        case .rightShift: return 60
        case .control, .leftControl: return 59
        case .rightControl: return 62
        case .option, .leftOption: return 58
        case .rightOption: return 61
        case .command, .leftCommand: return 55
        case .rightCommand: return 54
        case .f1: return 122
        case .f2: return 120
        case .f3: return 99
        case .f4: return 118
        case .f5: return 96
        case .f6: return 97
        case .f7: return 98
        case .f8: return 100
        case .f9: return 101
        case .f10: return 109
        case .f11: return 103
        case .f12: return 111
        case .space: return 49
        case .return: return 36
        case .tab: return 48
        case .delete: return 51
        case .backspace: return 51
        case .escape: return 53
        case .home: return 115
        case .end: return 119
        case .pageUp: return 116
        case .pageDown: return 121
        case .capsLock: return 57
        case .numLock: return 71
        case .scrollLock: return 107
        }
    }
}
