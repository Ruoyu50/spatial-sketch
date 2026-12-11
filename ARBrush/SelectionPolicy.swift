import Foundation

/// Mode and retained selection are separate: releasing a modifier does not call collapse.
enum SelectionPolicy {
    static func lastValid(_ selected:Set<Int>,order:[Int],valid:Range<Int>)->Int? {
        order.reversed().first {valid.contains($0) && selected.contains($0)}
    }
    static func collapse(_ selected:Set<Int>,last:Int?,valid:Range<Int>)->Set<Int> {
        guard let last,valid.contains(last),selected.contains(last) else {return []}
        return [last]
    }
    static func click(_ selected:Set<Int>,index:Int,additive:Bool)->Set<Int> {
        guard additive else {return [index]}
        var next=selected
        if next.contains(index) {next.remove(index)} else {next.insert(index)}
        return next
    }
}
