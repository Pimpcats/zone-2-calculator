import SwiftUI

/// Original vector keyframes for each machine or mat movement, scaled to the available width.
struct ExerciseDiagram: View {
    let id: String

    var body: some View {
        VStack(spacing: 3) {
            Canvas { context, size in
                let scale = size.width / 324
                context.scaleBy(x: scale, y: scale)
                var right = context
                right.translateBy(x: 174, y: 0)
                PoseArt(context: context).draw(id, false)
                PoseArt(context: right).draw(id, true)
                var path = Path()
                path.move(to: CGPoint(x: 154, y: 56))
                path.addLine(to: CGPoint(x: 170, y: 56))
                path.move(to: CGPoint(x: 164, y: 50))
                path.addLine(to: CGPoint(x: 170, y: 56))
                path.addLine(to: CGPoint(x: 164, y: 62))
                context.stroke(path, with: .color(ZA.lime),
                               style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
            }
            .aspectRatio(324.0 / 114.0, contentMode: .fit)
            HStack(spacing: 0) {
                Text(id == "plank" ? "Set up" : "Start").frame(maxWidth: .infinity)
                Text(id == "plank" ? "Hold" : "Finish").frame(maxWidth: .infinity)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(ZA.muted)
        }
        .padding(10)
        .background(ZA.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(description))
    }

    private var description: String {
        switch id {
        case "thrust": return "Keep feet planted. Lift hips until shoulders, hips and knees line up."
        case "press": return "Press the platform away with both feet. Leave a slight bend in your knees."
        case "abduction": return "Start seated with knees close. Open both knees against the pads."
        case "curl": return "Start seated with legs out. Pull heels down and under the seat."
        case "chest": return "Start with handles by the chest. Press forward."
        case "pull": return "Pull the overhead bar toward your upper chest."
        case "shoulders": return "Start with elbows bent. Press the handles upward."
        case "row": return "Keep your chest lifted. Draw the cable toward your lower ribs."
        case "crunch": return "Curl your ribs down toward your hips."
        case "bug": return "Lie on your back with knees raised. Lower opposite arm and leg, return and switch sides."
        case "plank": return "Elbows under shoulders. Lift your knees and hold a straight line from shoulders to heels."
        case "home.side": return "Lie on your side with the lower knee bent. Keep your hips stacked and lift the straight top leg. Repeat on both sides."
        case "home.kick": return "Start on hands and knees. Keep one knee bent at a right angle and lift the heel until the thigh is level with your torso. Switch sides."
        case "home.sumo": return "Stand with feet wide and toes turned out. Lower your hips between your knees, keeping knees in line with toes. Stand back up."
        case "home.hydrant": return "Start on hands and knees. Lift one bent knee out to the side, keeping your hips level. Lower and switch sides."
        case "home.bridge": return "Lie on your back with knees bent and feet wide. Lift your hips and gently press your knees apart. Keep both feet planted."
        default: return "Exercise diagram"
        }
    }
}

private struct PoseArt {
    let context: GraphicsContext

    init(context: GraphicsContext) { self.context = context }

    private let steel = Color(red: 0.41, green: 0.48, blue: 0.58)
    private let joint = Color(red: 0.67, green: 0.74, blue: 0.81)
    private let plate = Color(red: 0.21, green: 0.26, blue: 0.34)
    private let pad = Color(red: 0.30, green: 0.35, blue: 0.45)
    private let skin = Color(red: 0.95, green: 0.74, blue: 0.58)
    private let shade = Color(red: 0.71, green: 0.46, blue: 0.35)
    private let fabric = Color(red: 0.55, green: 0.56, blue: 0.83)
    private let far = Color(red: 0.34, green: 0.36, blue: 0.58)
    private let hair = Color(red: 0.34, green: 0.22, blue: 0.20)
    private let lime = ZA.lime
    private let focus = ZA.orange
    private let dark = ZA.ink
    private let sole = Color.white

    private enum Muscle: Equatable { case glute, quad, ham, chest, back, delt, core }

    private func line(_ color: Color, _ width: CGFloat, _ points: CGFloat...) {
        context.stroke(path(points), with: .color(color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func path(_ points: [CGFloat]) -> Path {
        var result = Path()
        result.move(to: CGPoint(x: points[0], y: points[1]))
        for i in stride(from: 2, to: points.count, by: 2) {
            result.addLine(to: CGPoint(x: points[i], y: points[i + 1]))
        }
        return result
    }

    private func shape(_ color: Color, _ points: CGFloat...) {
        context.fill(path(points), with: .color(color))
    }

    private func oval(_ color: Color, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        context.fill(Path(ellipseIn: CGRect(x: x - w, y: y - h, width: 2 * w, height: 2 * h)),
                     with: .color(color))
    }

    /// Use a local coordinate system to rotate reusable limb, face and shoe geometry.
    private func at(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat) -> PoseArt {
        var next = context
        next.translateBy(x: x, y: y)
        next.rotate(by: .degrees(Double(angle)))
        return PoseArt(context: next)
    }

    private func taper(_ color: Color, _ x: CGFloat, _ y: CGFloat, _ u: CGFloat,
                       _ v: CGFloat, _ r: CGFloat, _ s: CGFloat) {
        let length = hypot(u - x, v - y)
        let brush = at(x, y, atan2(v - y, u - x) * 180 / .pi)
        brush.shape(color, 0, -r, length, -s, length, s, 0, r)
        brush.oval(color, 0, 0, r, r)
        brush.oval(color, length, 0, s, s)
    }

    private func hinge(_ x: CGFloat, _ y: CGFloat) {
        oval(joint, x, y, 3, 3)
        oval(plate, x, y, 1.6, 1.6)
    }

    private func arrow(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) {
        let a = at(u, v, atan2(v - y, u - x) * 180 / .pi)
        line(lime, 2, x, y, u, v)
        a.line(lime, 2, -5, -4, 0, 0, -5, 4)
    }

    private func chair(_ x: CGFloat, _ y: CGFloat, _ right: CGFloat) {
        line(steel, 5, x-18, 106, right+15, 106)
        line(steel, 5, x, 105, x, y, right, y, right, 105)
        line(pad, 9, x-7, y-40, x-7, y, x+4, y+4, right, y+4)
    }

    private func arm(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat,
                     _ u: CGFloat, _ v: CGFloat) {
        taper(skin, x, y, a, b, 4.5, 3)
        taper(skin, a, b, u, v, 3.2, 2.1)
        oval(skin, u, v, 3.4, 3.4)
        oval(shade, u, v, 1.6, 1.6)
    }

    private func shoe(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat) {
        let p = at(x, y, angle)
        p.shape(lime, -4, -2, 2, -2, 8, 1, 13, 2, 14, 5, -4, 5)
        p.line(sole, 1.8, -4, 5, 14, 5)
        p.line(dark, 1.3, 3, 2, 5, 0)
    }

    private func leg(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ u: CGFloat,
                     _ v: CGFloat, _ angle: CGFloat, _ muscle: Muscle) {
        taper(fabric, x, y, a, b, 8.7, 4.6)
        taper(fabric, a, b, u, v, 4.8, 2.9)
        let t = at(x, y, atan2(b-y, a-x)*180 / .pi)
        if muscle == .glute || muscle == .quad {
            t.oval(focus, 1, 1, 8.6, 7.4)
        }
        if muscle == .quad {
            t.taper(focus, 6, -3, 23, -3, 4, 1.5)
        }
        if muscle == .ham {
            t.taper(focus, 5, 4, 24, 3, 4, 1.8)
        }
        line(skin, 5, u, v-1, u, v)
        shoe(u, v, angle)
    }

    private func frontLeg(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat,
                          _ u: CGFloat, _ v: CGFloat, _ side: CGFloat) {
        taper(fabric, x, y, a, b, 8, 6)
        taper(fabric, a, b, u, v, 5, 3)
        oval(far, a, b, 5, 4)
        oval(lime, u+side*2, v+2, 6, 4)
        line(sole, 1.4, u+side*2-5, v+5, u+side*2+5, v+5)
    }

    private func profile(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat,
                         _ angle: CGFloat, _ muscle: Muscle) {
        let p = at(x, y, atan2(x-u, v-y)*180 / .pi)
        let length = hypot(u-x, v-y)
        p.taper(skin, 0, 0, 0, length-6, 7, 6)
        p.oval(lime, 2, 7, 8, 7)
        p.shape(lime, -6, -3, 4, -3, 9, 8, 7, 14, -7, 14)
        p.taper(fabric, 0, length-7, 0, length, 7, 8.5)
        if muscle == .chest {
            p.oval(focus, 6, 6, 4.3, 5.7)
        }
        if muscle == .back {
            p.oval(focus, -4, 10, 3.7, 9)
        }
        if muscle == .core {
            p.oval(focus, 4, 19, 3.8, 7)
        }
        if muscle == .glute || muscle == .quad {
            p.oval(focus, -1, length+1, 8.3, 7.4)
        }
        let h = at(x, y, angle)
        h.taper(skin, 0, 0, 0, -9, 3.4, 3.5)
        h.oval(hair, -1, -14, 8, 8)
        h.oval(hair, -8, -19, 4.5, 4.5)
        h.oval(skin, 2, -12, 5.6, 7)
        h.shape(skin, 6, -15, 9, -11, 6, -11)
        h.oval(hair, -2, -17, 7, 4)
        h.oval(hair, -5, -13, 3.4, 5)
        h.oval(skin, -2, -12, 1.5, 1.5)
        h.oval(dark, 5, -13, 0.9, 0.9)
    }

    private func front(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ muscle: Muscle) {
        let p = at(x, y, 0)
        let length = v-y
        p.taper(skin, 0, 0, 0, length-6, 10, 8)
        p.shape(lime, -12, -3, 12, -3, 8, 14, -8, 14)
        p.line(lime, 6, -12, 0, 12, 0)
        p.shape(fabric, -10, length-7, 10, length-7, 13, length+3, -13, length+3)
        if muscle == .back {
            p.shape(focus, -12, 2, -6, 9, -7, 19)
            p.shape(focus, 12, 2, 6, 9, 7, 19)
        }
        p.taper(skin, 0, -1, 0, -9, 3.4, 3.5)
        p.oval(hair, 0, -14, 8, 8.4)
        p.oval(hair, 0, -22, 4.6, 4.4)
        p.oval(skin, 0, -12, 6.5, 7.4)
        p.oval(hair, -2, -19, 5, 2.1)
        p.oval(hair, 4, -18, 3, 2.1)
        p.oval(dark, -2.6, -13, 0.85, 0.85)
        p.oval(dark, 2.6, -13, 0.85, 0.85)
    }

    private func sideRaise(_ finish: Bool) {
        line(pad, 4, 7, 99, 143, 99)
        taper(far, 76, 85, 97, 93, 8, 5)
        taper(far, 97, 93, 123, 84, 5, 3)
        shoe(123, 84, 25)
        arm(40, 89, 20, 93, 25, 82)
        at(40, 77, -90).front(0, 0, 0, 36, .glute)
        arm(40, 65, 56, 76, 55, 95)
        if finish {
            leg(76, 69, 102, 53, 128, 37, -30, .glute)
            arrow(115, 70, 115, 55)
        } else {
            leg(76, 69, 105, 70, 134, 71, 0, .glute)
        }
    }

    private func donkeyKick(_ finish: Bool) {
        line(pad, 4, 6, 96, 143, 96)
        line(shade, 6, 109, 53, 109, 87, 117, 87)
        taper(far, 67, 55, 67, 88, 8, 5)
        taper(far, 67, 88, 37, 88, 5, 3)
        shoe(37, 88, 180)
        profile(102, 57, 60, 57, 87, .glute)
        arm(101, 57, 101, 75, 101, 92)
        line(skin, 4, 101, 92, 109, 92)
        if finish {
            leg(60, 57, 27, 57, 27, 27, 180, .glute)
            arrow(12, 67, 12, 44)
        } else {
            leg(60, 57, 60, 90, 30, 90, 180, .glute)
        }
    }

    private func sumoSquat(_ finish: Bool) {
        let shoulders: CGFloat = finish ? 51 : 29
        let hips: CGFloat = finish ? 77 : 55
        let knee: CGFloat = finish ? 31 : 19
        line(pad, 4, 16, 106, 134, 106)
        front(75, shoulders, 75, hips, .glute)
        for side in [CGFloat(-1), CGFloat(1)] {
            frontLeg(75 + side*8, hips, 75 + side*knee, 77, 75 + side*28, 99, side)
            oval(focus, 75 + side*12, hips, 4, 5)
            line(lime, 6, 75 + side*30, 101, 75 + side*38, 101)
            line(sole, 1.5, 75 + side*27, 104, 75 + side*40, 104)
            arm(75 + side*12, shoulders, 75 + side*19, shoulders+14, 75 + side*2, shoulders+5)
        }
        if finish {
            arrow(28, 37, 28, 58)
            arrow(122, 37, 122, 58)
        }
    }

    /// A rear three-quarter view separates the lateral knee lift from the kickback.
    private func hydrant(_ finish: Bool) {
        shape(plate, 9, 82, 56, 63, 145, 91, 104, 110)
        line(pad, 3, 9, 82, 104, 110, 145, 91)
        arm(63, 42, 63, 59, 63, 76)
        line(skin, 4, 63, 76, 57, 74)
        if finish {
            taper(fabric, 91, 54, 111, 39, 8, 5)
            taper(fabric, 111, 39, 130, 52, 5, 3)
            shoe(130, 52, 29)
            arrow(115, 81, 124, 65)
        } else {
            taper(fabric, 91, 54, 91, 84, 8, 5)
            taper(fabric, 91, 84, 110, 93, 5, 3)
            shoe(110, 93, 25)
        }
        taper(skin, 54, 46, 82, 57, 11, 9)
        shape(lime, 43, 51, 63, 37, 76, 46, 59, 60)
        line(lime, 8, 46, 50, 63, 42)
        arm(46, 51, 46, 68, 46, 85)
        line(skin, 4, 46, 85, 39, 83)
        oval(skin, 39, 44, 7, 8)
        oval(hair, 42, 41, 9, 8)
        oval(hair, 44, 33, 5, 5)
        line(fabric, 15, 77, 61, 91, 54)
        oval(focus, 91, 54, 8, 7)
        taper(far, 77, 61, 77, 91, 8, 5)
        taper(far, 77, 91, 96, 100, 5, 3)
        shoe(96, 100, 25)
    }

    /// The two planted feet stay fixed while the knees separate in depth.
    private func wideBridge(_ finish: Bool) {
        shape(plate, 6, 88, 33, 72, 144, 88, 117, 106)
        line(pad, 3, 6, 88, 117, 106, 144, 88)
        let x: CGFloat = finish ? 70 : 74
        let y: CGFloat = finish ? 66 : 88
        let farKnee: CGFloat = finish ? 119 : 107
        taper(far, x+10, y-7, farKnee, 45, 8, 5)
        taper(far, farKnee, 45, 115, 84, 5, 3)
        shoe(115, 84, 0)
        profile(38, 80, x, y, -89, .glute)
        leg(x, y, finish ? 95 : 89, 56, 96, 96, 0, .glute)
        arm(38, 82, 52, 90, 68, 95)
        if finish {
            arrow(73, 90, 73, 78)
            arrow(124, 35, 136, 25)
            arrow(86, 33, 74, 43)
        }
    }

    /// The two 150 × 114 panels share a ground line. Each pose is drawn from the
    /// equipment behind the athlete out to the handles and direction cues.
    func draw(_ id: String, _ finish: Bool) {
        switch id {
        case "home.side": sideRaise(finish)
        case "home.kick": donkeyKick(finish)
        case "home.sumo": sumoSquat(finish)
        case "home.hydrant": hydrant(finish)
        case "home.bridge": wideBridge(finish)
        case "thrust":
            line(steel, 5, 11, 106, 139, 106)
            line(steel, 4, 23, 104, 23, 66, 43, 66, 43, 104)
            line(pad, 10, 15, 63, 48, 63)
            line(plate, 5, 112, 103, 140, 103)
            hinge(23, 97)
            if finish {
                leg(74, 60, 109, 61, 109, 98, 0, .glute)
                profile(34, 55, 74, 60, -67, .glute)
                line(pad, 10, 73, 51, 82, 51)
                arm(34, 55, 48, 68, 72, 49)
                line(steel, 3, 22, 98, 76, 53)
                hinge(76, 53)
                arrow(83, 89, 83, 70)
            } else {
                leg(66, 80, 96, 67, 109, 98, 0, .glute)
                profile(34, 55, 66, 80, -50, .glute)
                line(pad, 10, 67, 72, 75, 74)
                arm(34, 55, 45, 73, 66, 68)
                line(steel, 3, 22, 98, 69, 74)
                hinge(69, 74)
            }
        case "press":
            line(steel, 5, 10, 105, 142, 105)
            line(steel, 4, 12, 105, 50, 56, 53, 105)
            line(pad, 9, 13, 56, 44, 88, 68, 88)
            line(plate, 5, 52, 103, 140, 15)
            line(steel, 5, 136, 19, 136, 102)
            if finish {
                line(pad, 6, 91, 13, 124, 46)
                line(joint, 2, 89, 15, 121, 48)
                leg(49, 80, 70, 54, 101, 34, -42, .quad)
                arrow(80, 86, 100, 66)
            } else {
                line(pad, 6, 74, 30, 107, 63)
                line(joint, 2, 72, 32, 104, 65)
                leg(49, 80, 54, 46, 84, 51, -42, .quad)
            }
            profile(23, 51, 49, 80, -26, .quad)
            arm(23, 51, 29, 75, 50, 86)
            hinge(21, 97)
        case "abduction":
            line(steel, 5, 26, 106, 124, 106)
            line(steel, 6, 75, 104, 75, 23)
            line(pad, 8, 49, 74, 101, 74)
            shape(plate, 55, 72, 55, 27, 95, 27, 95, 72)
            line(steel, 3, 44, 43, 44, 70, 106, 70, 106, 43)
            if finish {
                line(steel, 3, 75, 104, 29, 69, 29, 99, 121, 99, 121, 69, 75, 104)
                front(75, 31, 75, 65, .glute)
                arm(62, 31, 51, 45, 45, 61)
                arm(88, 31, 99, 45, 105, 61)
                frontLeg(66, 65, 40, 71, 37, 98, -1)
                frontLeg(84, 65, 110, 71, 113, 98, 1)
                line(pad, 8, 28, 63, 28, 74)
                line(pad, 8, 122, 63, 122, 74)
                arrow(57, 87, 45, 87)
                arrow(93, 87, 105, 87)
            } else {
                line(steel, 3, 75, 104, 53, 69, 53, 99, 97, 99, 97, 69, 75, 104)
                front(75, 31, 75, 65, .glute)
                arm(62, 31, 51, 45, 45, 61)
                arm(88, 31, 99, 45, 105, 61)
                frontLeg(66, 65, 62, 75, 61, 98, -1)
                frontLeg(84, 65, 88, 75, 89, 98, 1)
                line(pad, 8, 51, 67, 51, 78)
                line(pad, 8, 99, 67, 99, 78)
            }
            oval(focus, 62, 65, 3, 5)
            oval(focus, 88, 65, 3, 5)
        case "curl":
            chair(43, 61, 77)
            line(plate, 4, 38, 41, 38, 85, 109, 85, 109, 106)
            line(steel, 4, 53, 67, 84, 58)
            if finish {
                leg(48, 57, 82, 57, 75, 90, 8, .ham)
                line(steel, 4, 83, 58, 68, 81)
                oval(pad, 68, 81, 6, 6)
                hinge(68, 81)
                arrow(112, 68, 99, 88)
            } else {
                leg(48, 57, 82, 57, 115, 57, -85, .ham)
                line(steel, 4, 83, 58, 107, 67)
                oval(pad, 108, 67, 6, 6)
                hinge(108, 67)
            }
            profile(43, 23, 48, 57, -5, .ham)
            line(pad, 8, 72, 47, 80, 47)
            line(steel, 3, 43, 64, 65, 64, 65, 45)
            arm(43, 23, 45, 46, 65, 46)
        case "chest":
            chair(51, 68, 83)
            line(steel, 4, 21, 104, 21, 6, 79, 6)
            line(plate, 10, 27, 99, 27, 40)
            leg(56, 63, 87, 66, 93, 99, 0, .chest)
            profile(51, 30, 56, 63, -6, .chest)
            if finish {
                line(steel, 3, 79, 6, 99, 29, 99, 43)
                arm(51, 30, 75, 35, 98, 34)
                arrow(78, 53, 103, 53)
            } else {
                line(steel, 3, 79, 6, 69, 36, 69, 44)
                arm(51, 30, 44, 49, 69, 38)
            }
            hinge(79, 6)
        case "pull":
            line(steel, 4, 20, 106, 130, 106, 130, 8, 75, 8)
            line(plate, 11, 124, 102, 124, 46)
            line(pad, 7, 56, 80, 94, 80)
            line(steel, 4, 75, 78, 75, 105)
            oval(plate, 75, 8, 6, 6)
            hinge(75, 8)
            if finish {
                line(joint, 1.5, 75, 8, 75, 46)
                front(75, 45, 75, 73, .back)
                line(steel, 3, 28, 52, 45, 46, 105, 46, 122, 52)
                arm(64, 45, 54, 63, 39, 49)
                arm(86, 45, 96, 63, 111, 49)
                arrow(26, 22, 26, 39)
            } else {
                line(joint, 1.5, 75, 8, 75, 11)
                line(steel, 3, 28, 17, 45, 11, 105, 11, 122, 17)
                front(75, 45, 75, 73, .back)
                arm(64, 45, 51, 29, 39, 14)
                arm(86, 45, 99, 29, 111, 14)
            }
            frontLeg(67, 72, 61, 78, 60, 99, -1)
            frontLeg(83, 72, 89, 78, 90, 99, 1)
            line(pad, 6, 53, 68, 97, 68)
        case "shoulders":
            line(steel, 5, 26, 106, 124, 106)
            line(steel, 6, 75, 104, 75, 35)
            line(pad, 8, 51, 79, 99, 79)
            shape(plate, 55, 75, 55, 39, 95, 39, 95, 75)
            if finish {
                line(steel, 3, 64, 10, 44, 10, 44, 66, 106, 66, 106, 10, 86, 10)
                front(75, 46, 75, 73, .delt)
                arm(64, 46, 56, 29, 55, 10)
                arm(86, 46, 94, 29, 95, 10)
                arrow(118, 39, 118, 15)
            } else {
                line(steel, 3, 26, 34, 46, 34, 60, 62, 90, 62, 104, 34, 124, 34)
                front(75, 46, 75, 73, .delt)
                arm(64, 46, 42, 51, 39, 34)
                arm(86, 46, 108, 51, 111, 34)
            }
            oval(focus, 63, 46, 5, 4)
            oval(focus, 87, 46, 5, 4)
            frontLeg(67, 72, 61, 78, 60, 99, -1)
            frontLeg(83, 72, 89, 78, 90, 99, 1)
        case "row":
            line(steel, 5, 9, 106, 140, 106)
            line(steel, 4, 21, 105, 21, 80, 49, 80, 49, 105)
            line(pad, 7, 14, 79, 59, 79)
            line(steel, 5, 132, 103, 132, 18)
            line(plate, 10, 139, 99, 139, 52)
            line(steel, 5, 99, 105, 114, 77)
            leg(38, 70, 71, 64, 97, 90, -63, .back)
            profile(33, 31, 38, 70, -4, .back)
            if finish {
                line(joint, 1.5, 51, 53, 132, 55)
                line(steel, 4, 51, 47, 51, 59)
                arm(33, 31, 24, 55, 51, 53)
                arrow(102, 38, 72, 38)
            } else {
                line(joint, 1.5, 83, 47, 132, 55)
                line(steel, 4, 82, 41, 82, 53)
                arm(33, 31, 57, 43, 82, 47)
            }
            hinge(132, 55)
        case "crunch":
            chair(48, 67, 82)
            line(steel, 4, 23, 104, 23, 5, 65, 5)
            line(plate, 11, 15, 100, 15, 42)
            leg(56, 63, 88, 65, 83, 97, 0, .core)
            line(steel, 4, 64, 84, 94, 84)
            oval(pad, 94, 84, 6, 6)
            if finish {
                line(joint, 2, 65, 5, 95, 40)
                profile(78, 37, 56, 63, 47, .core)
                line(pad, 7, 81, 42, 87, 50)
                arm(78, 37, 80, 57, 96, 44)
                arrow(103, 20, 111, 39)
            } else {
                line(joint, 2, 65, 5, 69, 23)
                profile(51, 29, 56, 63, -6, .core)
                line(pad, 7, 58, 23, 69, 34)
                arm(51, 29, 67, 46, 69, 26)
            }
            hinge(65, 5)
        case "bug":
            line(pad, 4, 5, 94, 145, 94)
            line(far, 9, 88, 82, 83, 50, 114, 50)
            shoe(114, 50, -90)
            if finish {
                line(shade, 6, 52, 83, 31, 73, 9, 68)
                leg(88, 84, 115, 79, 141, 75, -90, .core)
                arrow(24, 39, 14, 53)
                arrow(137, 41, 137, 57)
            } else {
                line(shade, 6, 52, 80, 47, 40)
                leg(88, 84, 94, 54, 124, 54, -90, .core)
            }
            profile(52, 84, 88, 84, -84, .core)
            arm(52, 84, 56, 62, 56, 41)
        case "plank":
            line(pad, 4, 7, 92, 143, 92)
            if finish {
                leg(81, 64, 48, 72, 15, 76, 85, .core)
                profile(116, 56, 81, 64, 80, .core)
                arm(116, 56, 115, 85, 140, 85)
                line(lime, 1, 12, 62, 105, 42)
            } else {
                leg(80, 68, 48, 85, 19, 84, 180, .core)
                profile(112, 55, 80, 68, 85, .core)
                arm(112, 55, 109, 85, 136, 85)
            }
        default:
            break
        }
    }
}
