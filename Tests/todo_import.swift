import Foundation
@testable import FocusGarden

@main enum TodoImportTest {
    static func main() {
        let lines = TodoImport.lines(in: """

            - [ ] 写周报
              - [x] 已归档
              - [ ] 补两张图
            * [X] Already finished
            + [ ] Write summary
            3. Update figures
            4) [ ] Review
            5、复核
            ☐ Send
            ☑ Sent
            ~~Done~~
            """)
        precondition(lines.map(\.title) == ["写周报", "补两张图", "Write summary", "Update figures", "Review", "复核", "Send"])
        precondition(lines.map(\.id) == [1, 3, 5, 6, 7, 8, 9])

        let choices = TodoImport.lines(in: "private context\r\n- [ ] Same\r\n\t• Same\r\n")
        precondition(choices[1] == .init(id: 1, title: "Same"))
        precondition(choices[2] == .init(id: 2, title: "Same"))
        precondition(TodoImport.lines(in: "  \n* [ ]\n +\n- [x] Done\n✅ Done\n").isEmpty)
        precondition(TodoImport.lines(in: "  Complete this  ").first?.title == "Complete this")
        let literal = ["3.2 release", "-10%", "+123", "*italic*", "👨‍👩‍👧‍👧 🐾", String(repeating: "字", count: 1000)]
        precondition(TodoImport.lines(in: literal.joined(separator: "\n")).map(\.title) == literal)
        print("todo import ok")
    }
}
