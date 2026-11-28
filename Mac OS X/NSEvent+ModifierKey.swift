import AppKit
import Carbon.HIToolbox

extension NSEvent {
    /// The device flags of the left and right modifier keys, in the low bits
    /// of `modifierFlags` (NX_DEVICE…KEYMASK in IOLLEvent.h).
    private enum DeviceFlag {
        static let leftControl: UInt = 0x0000_0001
        static let leftShift: UInt = 0x0000_0002
        static let rightShift: UInt = 0x0000_0004
        static let leftCommand: UInt = 0x0000_0008
        static let rightCommand: UInt = 0x0000_0010
        static let leftOption: UInt = 0x0000_0020
        static let rightOption: UInt = 0x0000_0040
        static let rightControl: UInt = 0x0000_2000
    }

    /// The state of the modifier key of a `flagsChanged` event after the
    /// event: true when the key is down, false when it is up, and nil when
    /// the key is not Shift, Control, Option, Command, Caps Lock or Fn.
    ///
    /// Each event carries the state of its own key, so this does not depend
    /// on earlier events, which a window misses while it is not the key
    /// window. Left and right keys count apart, so the release of one Shift
    /// key is up while the other Shift key stays down. Caps Lock is down
    /// while it is locked.
    var modifierKeyIsDown: Bool? {
        switch Int(keyCode) {
        case kVK_Shift: return isDown(.shift, side: DeviceFlag.leftShift, other: DeviceFlag.rightShift)
        case kVK_RightShift: return isDown(.shift, side: DeviceFlag.rightShift, other: DeviceFlag.leftShift)
        case kVK_Control: return isDown(.control, side: DeviceFlag.leftControl, other: DeviceFlag.rightControl)
        case kVK_RightControl: return isDown(.control, side: DeviceFlag.rightControl, other: DeviceFlag.leftControl)
        case kVK_Option: return isDown(.option, side: DeviceFlag.leftOption, other: DeviceFlag.rightOption)
        case kVK_RightOption: return isDown(.option, side: DeviceFlag.rightOption, other: DeviceFlag.leftOption)
        case kVK_Command: return isDown(.command, side: DeviceFlag.leftCommand, other: DeviceFlag.rightCommand)
        case kVK_RightCommand: return isDown(.command, side: DeviceFlag.rightCommand, other: DeviceFlag.leftCommand)
        case kVK_CapsLock: return modifierFlags.contains(.capsLock)
        case kVK_Function: return modifierFlags.contains(.function)
        default: return nil
        }
    }

    /// Returns true when the key with the device flag `side` is down. When
    /// the event has neither device flag of the pair, as some keyboards and
    /// remote sessions send, this uses the shared `flag` instead.
    private func isDown(_ flag: NSEvent.ModifierFlags, side: UInt, other: UInt) -> Bool {
        let device = modifierFlags.rawValue
        if device & (side | other) == 0 {
            return modifierFlags.contains(flag)
        }
        return device & side != 0
    }
}
