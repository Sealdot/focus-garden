import SwiftUI
import ImageIO
import UniformTypeIdentifiers

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255,
                  green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let paper = Color(hex: 0xF7F5EE)
    static let ink = Color(hex: 0x243C35)
    static let moss = Color(hex: 0x325548)
    static let muted = Color(hex: 0x596B60)
    static let rule = Color(hex: 0xD7D9CB)
    static let terra = Color(hex: 0x9D5135)
}

// The room and cat share a small pixel grid, including the independent breathing and tail frames.
private struct Pixels {
    let g: CGContext
    let theme: RoomTheme

    private func fill(_ rgb: Int) {
        let r = Double(rgb >> 16 & 255), v = Double(rgb >> 8 & 255), b = Double(rgb & 255)
        let channels: (Double,Double,Double)
        switch theme {
        case .daylight: channels = (r,v,b)
        case .dusk: channels = (min(255, r * 0.94 + 22), v * 0.82 + 13, b * 0.84 + 18)
        case .night:
            switch rgb {
            case 0x9FC2B3, 0xBDD3BB, 0xD4D6AD: channels = (66,85,115)
            case 0xF9DF9A, 0xE4C993: channels = (242,218,151)
            default: channels = (r * 0.61 + 12, v * 0.62 + 17, b * 0.72 + 33)
            }
        }
        g.setFillColor(red: channels.0/255, green: channels.1/255, blue: channels.2/255, alpha: 1)
    }
    func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Int) {
        fill(color)
        g.fill(CGRect(x: x, y: y, width: w, height: h))
    }
    func poly(_ points: [(Int,Int)], _ color: Int) {
        guard let first = points.first else { return }
        g.beginPath()
        g.move(to: CGPoint(x: first.0, y: first.1))
        for p in points.dropFirst() { g.addLine(to: CGPoint(x: p.0, y: p.1)) }
        g.closePath()
        fill(color)
        g.fillPath()
    }
    func oval(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: Int) {
        // Draw each scanline on whole pixels to keep curved silhouettes in the same style.
        for row in 0..<h {
            let dy = (Double(row) + 0.5) / Double(h) * 2 - 1
            let inset = Int((Double(w) * (1 - sqrt(max(0,1 - dy * dy))) / 2).rounded())
            rect(x + inset, y + row, max(1, w - 2 * inset), 1, color)
        }
    }
    func leaves(_ x: Int, _ y: Int, _ size: Int) {
        for (dx,dy, shade) in [(-7,-6,0x647653),(1,-11,0x4B715A),(-12,-15,0x819665),(5,-20,0x729060),(-3,-24,0x597857)] {
            let a = x + dx * size, b = y + dy * size
            poly([(x,y),(a,b),(a + 3*size,b+size),(x+size,y)], 0x606B4B)
            oval(a-3*size,b-2*size,7*size,4*size,shade)
        }
    }
    func book(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ cover: Int) {
        rect(x,y,w,h,cover); rect(x+1,y+2,w-2,1,0xCFBD94)
        rect(x+1,y+h-3,w-2,1,0xD6C29F)
    }
    func room(growth: Int) {
        // Limewashed wall, skirting, honey-coloured floorboards.
        rect(0,0,240,146,0xDDD8B9); rect(0,75,240,9,0xD5D0B0)
        rect(0,84,240,4,0xACAC8B); rect(0,88,240,3,0x7F8066)
        rect(0,91,240,55,0xBC956C)
        for y in [97,105,116,130,145] {
            rect(0,y,240,1,0x9D805E); rect(0,y+1,240,1,0xD0AB7B)
        }
        for (x,y,h) in [(18,92,5),(87,98,7),(157,106,10),(217,117,13),(46,131,14)] {
            rect(x,y,1,h,0x94795A)
        }
        // Long stripe of afternoon sun below the mullions.
        poly([(22,74),(98,74),(172,128),(79,128)],0xD5B483)
        poly([(53,89),(56,89),(112,128),(108,128)],0xB6A17D)
        rect(12,8,95,71,0xC2BE9F); rect(9,5,95,72,0x766F54)
        rect(11,7,91,68,0xB88E62); rect(14,10,85,62,0x9FC2B3)
        rect(14,27,85,22,0xBDD3BB); rect(14,46,85,25,0xD4D6AD)
        oval(72,16,10,10,0xF9DF9A)
        rect(26,18,14,2,0xE3E5CF); rect(33,16,9,2,0xE3E5CF)
        rect(58,31,16,2,0xE3E5CF)
        poly([(14,44),(27,39),(43,44),(61,34),(78,43),(99,33),(99,70),(14,70)],0x95AB8D)
        poly([(14,56),(33,44),(49,51),(68,43),(82,49),(99,42),(99,70),(14,70)],0x779884)
        for x in stride(from: 16, to: 100, by: 6) {
            let top = 47 + (x*7)%11
            poly([(x-2,67),(x+1,top),(x+5,67)],0x557E6C)
        }
        rect(14,66,85,6,0x6C9275); rect(54,10,3,62,0x947655)
        rect(57,10,1,62,0xE2C597); rect(14,39,85,3,0xA98A62)
        rect(7,73,99,4,0xB18C61); rect(8,77,98,2,0x7D765A)
        // A pulled-back linen curtain.
        poly([(7,3),(32,3),(29,16),(24,26),(18,37),(16,43),(18,65),(8,68)],0xE6CA98)
        poly([(13,5),(18,5),(13,41),(13,66),(10,67)],0xCFB286)
        poly([(22,5),(25,5),(20,25),(15,42)],0xCFB286)
        rect(8,41,10,2,0xA57C54); rect(5,3,101,2,0x726C54)
        // Small framed botanical print and project keepsakes on a picture ledge.
        rect(118,16,23,29,0xB3B197); rect(116,14,23,29,0x7D745B)
        rect(118,16,19,25,0xF1E5C7); rect(126,23,1,14,0x738063)
        oval(121,23,6,4,0x82926C); oval(127,20,5,4,0x71866B); oval(127,29,6,4,0xA0A179)
        rect(150,31,65,3,0x9F7956); rect(151,34,64,2,0xB9AF92)
        book(154,18,4,13,0x647E70); book(159,15,5,16,0xB67554); book(165,19,4,12,0xAB9B70)
        for i in 0..<min(growth,5) {
            let x = 173 + i*7
            rect(x,22,6,9,0xF9EBC9); rect(x+1,23,4,5,i.isMultiple(of: 2) ? 0x8DA795 : 0xC98E62)
        }
        // Writing desk with lamp, open notebook, drawer and stool.
        rect(108,80,88,5,0x846C4F); rect(107,78,91,3,0xBD9366)
        rect(112,85,4,23,0x8E7658); rect(189,85,4,23,0x846C51)
        rect(166,85,23,9,0xAB865F); rect(175,88,6,2,0x675E47)
        rect(120,74,13,3,0x627362)
        poly([(125,74),(126,58),(129,53),(131,54),(129,60),(128,74)],0x666E58)
        poly([(122,48),(132,48),(139,58),(119,58)],0x4E7362)
        rect(119,58,20,2,0xC4B27D); rect(122,60,14,1,0xE4C993)
        poly([(140,74),(149,72),(155,74),(162,73),(169,75),(167,77),(155,76),(141,77)],0xF4E9C8)
        rect(154,74,1,3,0xAA9C75)
        rect(177,70,6,7,0xD9C4A0); rect(183,71,3,4,0xA69170)
        rect(138,93,21,3,0x9A7855); rect(140,96,3,13,0x876F52); rect(154,96,3,13,0x876F52)
        // Plant, woven rug, little stack of journals.
        leaves(218,89,1); leaves(216,81,1)
        rect(210,89,16,3,0xAB7658)
        poly([(211,92),(225,92),(223,103),(213,103)],0xC68B68)
        rect(213,93,2,8,0xD59F7B)
        oval(46,106,108,29,0xA88D67); oval(43,104,108,29,0xAA755B)
        oval(46,105,102,26,0xD5AD86); oval(49,106,96,24,0xB98065)
        oval(53,107,88,21,0xC99574)
        for x in stride(from: 64, to: 132, by: 6) { rect(x,129,2,1,0xE1BB94) }
        rect(14,107,19,3,0x6D8070); rect(15,105,19,2,0xDBCBA8); rect(16,102,18,3,0xB57D5E)
        // Sparse grain is deterministic, so the room stays still between animation frames.
        for i in 0..<28 {
            let x = (i * 53 + 11) % 238, y = 132 + (i*7)%13
            rect(x,y,2 + i%4,1,0xAE8C67)
        }
    }
    func cat(coat: Coat, resting: Bool, frame: Int, pleased: Bool, alert: Bool = false, headphones: Bool = false,
             looking: Bool = false, stretch: Bool = false, liftHead: Bool = false) {
        let fur: Int, shade: Int, patch: Int
        switch coat {
        case .honey: (fur,shade,patch) = (0xDEAA69,0xA77449,0xBC844E)
        case .smoke: (fur,shade,patch) = (0x9AA9AA,0x717E80,0x788B8E)
        case .calico: (fur,shade,patch) = (0xEDDFC1,0xBAA787,0xAB7652)
        }
        let dark = 0x66563F, cream = 0xF1DDB5
        oval(71,115,52,7,0xA77D5D)
        let y = resting ? 104 : 98
        let lift = resting && frame % 4 == 1 ? -1 : 0
        oval(86,y+lift,33,resting ? 15 : 21,dark)
        oval(87,y+lift,31,resting ? 14 : 20,fur)
        oval(99,y+2+lift,14,6,patch); rect(106,y+6+lift,5,3,patch)
        if stretch {
            let dx = (frame % 3) - 1
            oval(113, 100, 7, 14, shade)
            rect(115 + dx, 96, 5, 9, patch)
            oval(114 + 2*dx, 94, 6, 6, fur)
        } else if alert {
            // Tail straight up while the companion watches the last stretch.
            rect(115,99,4,14,shade); rect(116,98,4,8,patch)
        } else {
            // The tail curls toward the paws.
            oval(104,113,18,7,shade); oval(106,113,14,4,fur)
            rect(118,112+(frame%3 == 0 ? -1 : 0),4,5,patch)
        }
        let hx = 84, hy = resting ? 104 : (liftHead ? 94 : 96)
        poly([(hx-10,hy+5),(hx-11,hy-5),(hx-3,hy),(hx+3,hy),(hx+11,hy-5),(hx+10,hy+7)],dark)
        poly([(hx-9,hy+4),(hx-9,hy-3),(hx-2,hy+2),(hx+2,hy+2),(hx+9,hy-3),(hx+9,hy+7)],fur)
        rect(hx-8,hy-1,2,3,0xC78F79); rect(hx+6,hy,2,2,0xC78F79)
        oval(hx-11,hy,23,15,dark); oval(hx-10,hy,21,14,fur)
        rect(hx-2,hy,2,3,patch); rect(hx+2,hy,2,3,patch)
        if coat == .calico { oval(hx+3,hy+1,7,6,0x62665B) }
        oval(hx-6,hy+8,13,5,cream)
        let sleepy = (resting || pleased || frame == 5 || (stretch && frame % 2 == 1)) && !alert
        let gaze = looking && !sleepy ? -2 : 0
        rect(hx-6+gaze,hy+6,sleepy ? 4 : (alert ? 3 : 2),sleepy ? 1 : (alert ? 4 : 3),dark)
        rect(hx+4+gaze,hy+6,sleepy ? 4 : (alert ? 3 : 2),sleepy ? 1 : (alert ? 4 : 3),dark)
        rect(hx,hy+9,2,1,0xA36C5B)
        rect(hx-12,hy+8,4,1,shade); rect(hx+9,hy+9,4,1,shade)
        oval(78,116,10,4,cream); oval(91,116,11,4,cream)
        if pleased {
            let dy = frame%3 + (headphones ? 12 : 0)
            poly([(79,89-dy),(82,89-dy),(84,91-dy),(86,89-dy),(89,89-dy),(89,93-dy),(84,98-dy),(79,93-dy)],0xB7614C)
        }
    }
    /// The plant blooms at stage six. Its first leaf marks the first saved effort.
    func plant(x: Int, base: Int, stage: Int) {
        poly([(x-7,base),(x+9,base),(x+7,base+8),(x-5,base+8)],0x9A6248)
        rect(x-8,base-2,19,3,0xB5765A)
        var top = base - 2
        for i in 0..<min(max(stage, 0), 6) {
            rect(x, top-4, 1, 4, 0x5F7A55)
            if i % 2 == 0 { oval(x-7, top-4, 6, 3, 0x6D8B5F) } else { oval(x+2, top-4, 6, 3, 0x7E9A6B) }
            top -= 4
        }
        if stage >= 6 { oval(x-3, top-4, 6, 5, 0xD98E73) }
    }
}

#if os(macOS)
private extension Pixels {
    /// Day and night share one celestial slot. Keep every mark inside the
    /// transparent strip between the status bubble and the cat.
    func sky(_ sky: DeskSky) {
        let step = sky.step
        let drift = 4 - abs(8 - step)
        let sun = sky.position.sun, moon = sky.position.moon
        let lowSun = sky.period == .dawn || sky.period == .sunset
        let night = sky.light == .moon
        let weather = sky.weather
        let cloudy = weather != nil && weather != .clear && weather != .partlyCloudy
        let center = night ? moon.x : sun.x
        let left = center > 70 ? 22 : 98

        func cloud(_ x: Int, _ y: Int, _ edge: Int, _ shade: Int, _ light: Int) {
            rect(x, y, 26, 2, edge)
            rect(x + 3, y - 3, 19, 4, edge)
            rect(x + 8, y - 6, 9, 4, edge)
            rect(x + 10, y - 7, 5, 1, edge)
            rect(x + 1, y - 1, 23, 2, shade)
            rect(x + 4, y - 3, 16, 3, light)
            rect(x + 8, y - 5, 9, 4, light)
            rect(x + 10, y - 6, 5, 1, light)
            rect(x + 17, y - 2, 5, 2, shade)
            rect(x - 4, y + 1, 3, 1, shade)
        }
        func sparkle(_ cx: Int, _ cy: Int, _ offset: Int, _ color: Int) {
            let beat = abs(8 - (step + offset) % 16)
            let size = beat < 2 ? 2 : beat < 5 ? 1 : 0
            rect(cx - size, cy, size * 2 + 1, 1, color)
            rect(cx, cy - size, 1, size * 2 + 1, color)
            if size > 0 { rect(cx, cy, 1, 1, 0xFFF9DB) }
        }

        if !cloudy {
            if night {
                for (i, x) in [20, 37, 52, 70, 86, 103, 122].enumerated() {
                    if abs(x - moon.x) < 10 { continue }
                    sparkle(x, [79, 70, 76, 82, 71, 80, 74][i], i * 5, i % 2 == 0 ? 0xEEC977 : 0x91B9DE)
                }
            } else if sky.period == .sunset {
                for i in 0...1 {
                    let x = left + drift + 3 + i * 14, y = 78 - i * 5
                    let dy = (step / 2 + i) % 2 == 0 ? -2 : 0
                    rect(x - 1, y, 3, 1, 0x704D59)
                    for sign in [-1, 1] {
                        rect(x + 2 * sign, y - 1, 1, 2, 0x704D59)
                        rect(x + 3 * sign - 1, y + dy, 3, 1, 0x704D59)
                    }
                }
                rect(left - 3 + drift, 83, 26, 1, 0xD88072)
                rect(left + 7 + drift, 82, 17, 1, 0xFFB087)
            } else if weather != .clear && weather != .partlyCloudy {
                if lowSun {
                    cloud(left + drift, 80, 0xB78382, 0xF5B99D, 0xFFE1B8)
                } else {
                    cloud(left + drift, 79, 0x749DA9, 0xB1D5DC, 0xFFFAE7)
                }
            } else if weather == .clear {
                sparkle(left + 3, 78, 1, 0xF1B566)
                sparkle(left + 17, 73, 8, 0xFFF2AF)
            }

            switch sky.light {
            case .sun:
                let x = sun.x, y = sun.y, diameter = sun.diameter
                let l = x - diameter / 2, top = y - diameter / 2
                let spread = diameter / 2 + (drift > 1 ? 3 : 2)
                for sign in [-1, 1] {
                    rect(x + sign * spread, y - 1, 1, 3, 0xECA542)
                    rect(x - 1, y + sign * spread, 3, 1, 0xECA542)
                }
                oval(l, top, diameter, diameter, lowSun ? 0xB65E46 : 0xCE813E)
                oval(l + 1, top + 1, diameter - 2, diameter - 2, lowSun ? 0xF18754 : 0xF9BE46)
                oval(l + 2, top + 2, diameter - 4, diameter - 5, lowSun ? 0xFFB464 : 0xFFE37C)
                rect(l + 4, top + 3, 4, 2, 0xFFF1AF)
                if lowSun {
                    rect(x - 10 + drift, y + 4, 17, 2, 0xF9B08F)
                    rect(x - 3 - drift, y + 7, 12, 1, 0xC67276)
                }
            case .moon:
                // The projected height is clamped at the horizon. After
                // moonset the disk remains a low phase marker until sunrise.
                lunarDisk(sky.position)
            }
        }

        switch weather {
        case .partlyCloudy:
            cloud(min(103, max(20, center + (center < 72 ? 5 : -30))) + drift, 83,
                  0x7391A6, 0xB5D0DE, night ? 0xC3C5EB : 0xFFF6E0)
        case .fog:
            for row in 0..<4 {
                let x = 20 + row * 6 + (row % 2 == 0 ? drift : -drift)
                rect(x, 71 + row * 4, 36, 2, row % 2 == 0 ? 0x9EB5C3 : 0xDCE7E7)
                rect(x + 46, 71 + row * 4, 32 - row * 4, 2, 0xBED0CF)
            }
        case .rain, .storm, .snow, .overcast:
            let storm = weather == .storm, snow = weather == .snow
            let light = snow ? 0xF0F7FA : storm ? 0x8990B6 : 0xB1C8D3
            for (i, x) in [22, 60, 98].enumerated() {
                let y = i == 1 ? 73 : 76
                let base = x + drift / 2
                cloud(base, y, 0x52677F, storm ? 0x6F7697 : 0x85A4B9, light)
                if weather == .overcast {
                    rect(base - 3 + drift, y + 4, 21, 1, 0x90ABBA)
                } else if storm && i == 1 {
                    poly([(base+12,y+2),(base+17,y+2),(base+14,y+6),(base+18,y+6),
                          (base+10,y+14),(base+12,y+8),(base+8,y+8)], 0xF8B745)
                    rect(base + 12, y + 4, 2, 3, 0xFFF2AE)
                } else {
                    for j in 0..<3 {
                        let fall = (step + i * 3 + j * 5) % 8
                        let px = base + j * 9 + 3 + (snow ? drift / 2 : -fall / 3)
                        let py = y + 3 + fall
                        if snow {
                            rect(px - 1, py, 3, 1, 0x8FC5E4)
                            rect(px, py - 1, 1, 3, 0xFFFDF3)
                        } else {
                            rect(px, py, 1, 2, 0x4F92C5)
                            rect(px - 1, py + 1, 1, 1, 0x92D9F1)
                        }
                    }
                }
            }
        default: break
        }
    }

    /// Intersect the visible sphere with the illuminated hemisphere. Keep the
    /// unlit pixels transparent so the real wallpaper shows through the crescent.
    func lunarDisk(_ position: SkyPosition) {
        let moon = position.moon, diameter = moon.diameter
        let radius = Double(diameter) * 0.5
        // A very thin crescent can be smaller than one pixel. Use a muted,
        // unlit disk for earthshine near new moon, never a second light.
        if position.illumination < 0.045 {
            let x = moon.x - diameter / 2, y = moon.y - diameter / 2
            oval(x, y, diameter, diameter, 0x8894BB)
            oval(x + 1, y + 1, diameter - 2, diameter - 2, 0x475370)
        }
        let towardViewer = 2 * position.illumination - 1
        let transverse = sqrt(max(0, 1 - towardViewer * towardViewer))
        let lx = cos(position.lightAngle) * transverse
        let ly = sin(position.lightAngle) * transverse
        for row in 0..<diameter {
            let y = (radius - Double(row) - 0.5) / radius
            for column in 0..<diameter {
                let x = (Double(column) + 0.5 - radius) / radius
                let depth = 1 - x*x - y*y
                guard depth >= 0 else { continue }
                let light = lx*x + ly*y + towardViewer * sqrt(depth)
                guard light > 0 else { continue }
                let color = depth < 0.22 ? 0xC6955A : light < 0.18 || y < -0.42 ? 0xF6C978 : 0xFFF0B2
                rect(moon.x - diameter / 2 + column, moon.y - diameter / 2 + row, 1, 1, color)
            }
        }
    }

    // The front edge of the mat stays visible below both cat poses.
    func pawRoom(_ art: BrewFrame) {
        if art.decor.contains(.shelf) {
            rect(13, 89, 23, 28, 0x584435)
            rect(15, 91, 19, 23, 0x866343)
            rect(12, 88, 25, 3, 0xCEA36E)
            rect(13, 102, 22, 2, 0xC39568)
            for (i, color) in [0xCB7761, 0xEEC77F, 0x6D9B8E, 0xAAB7CE].enumerated() {
                let x = 16 + i * 4, y = 92 + i % 3
                rect(x, y, 3, 102 - y, color)
                rect(x, y + 2, 3, 1, 0xFFF0C3)
            }
            rect(26, 106, 6, 7, 0x8CA599)
            rect(28, 108, 2, 1, 0xFFF0C3)
        }
        if art.decor.contains(.dusk) && !art.liveSky {
            oval(111, 72, 13, 13, 0xFFDB8E)
            oval(115, 71, 10, 10, 0x716589)
            for (x, y) in [(103, 76), (128, 89), (57, 81)] {
                rect(x, y-1, 1, 3, 0xFFE8AC)
                rect(x-1, y, 3, 1, 0xFFE8AC)
            }
        }
        let moss = art.decor.contains(.rug)
        let edge = moss ? 0x315346 : 0x805042
        let weave = moss ? 0x79A88B : 0xDA9166
        if art.dailyStage > 0 || moss {
            rect(60, 115, 68, 10, edge)
            rect(64, 117, 61, 10, edge)
            rect(62, 116, 64, 8, weave)
            rect(65, 118, 59, 8, weave)
            for x in [60, 126] {
                for y in stride(from: 117, through: 124, by: 3) { rect(x, y, 3, 1, 0xF8DD9B) }
            }
        }
        if art.dailyStage >= 4 {
            poly([(102, 96), (107, 90), (126, 94), (131, 92), (129, 114), (124, 118), (107, 116)], 0x39585A)
            poly([(105, 97), (108, 92), (125, 96), (129, 95), (127, 113), (123, 116), (107, 114)], 0x7DABA4)
            rect(109, 94, 6, 2, 0xC6DBC1)
            rect(116, 96, 7, 2, 0xC6DBC1)
            rect(123, 100, 2, 10, 0x548581)
        }
    }

    func pawKeepsakes(_ art: BrewFrame) {
        let stage = art.dailyStage
        guard stage > 0 else { return }
        if stage >= 3 {
            oval(65, 109, 13, 10, 0x87502F)
            oval(66, 109, 11, 8, 0xE3A353)
            rect(69, 110, 5, 1, 0xFFDD92)
            for (x,y) in [(68,112), (73,111), (71,114), (75,114)] { rect(x, y, 2, 2, 0x74412B) }
        }
        if stage >= 5 {
            let y = art.pose == .working ? 105 : 100
            poly([(97,y+4),(101,y),(112,y),(118,y+4),(120,115),(99,117)], 0x873F37)
            poly([(99,y+4),(102,y+1),(111,y+1),(116,y+5),(118,114),(100,115)], 0xC65B45)
            rect(100, 111, 18, 2, 0xFFC477)
            rect(103, y+2, 2, 13-(y-100), 0xF18C60)
            rect(111, y+3, 2, 12-(y-100), 0xF18C60)
            for x in stride(from: 101, to: 119, by: 4) { rect(x, 115, 2, 2, 0xFFDA88) }
        }
        let moss = art.decor.contains(.rug)
        rect(68, 119, 54, 7, moss ? 0x31594D : 0x834536)
        for i in 0..<max(1, stage-1) {
            let x = 73 + 13 * i
            let ink = stage == 1 ? (moss ? 0x89AE95 : 0xB87B61) : stage >= 5 ? 0xFFCE4C : 0xFFF0C2
            rect(x, 121, 1, 2, ink)
            rect(x+2, 120, 1, 2, ink)
            rect(x+4, 120, 1, 2, ink)
            rect(x+6, 121, 1, 2, ink)
            rect(x+2, 123, 3, 2, ink)
            rect(x+1, 124, 5, 1, ink)
        }
    }

    /// The pot rotates about its spout so the stream always lands in the cup.
    func pour(_ frame: Int) {
        let travel = max(0, 3 - frame, frame - 16)
        g.saveGState()
        g.translateBy(x: CGFloat(49 - travel), y: CGFloat(85 - travel))
        g.rotate(by: CGFloat(3 - travel) * 0.12)
        let ink = 0x294944, glaze = 0x70AB95, shine = 0xC3E3BD
        // Handle, tapered enamel body and long spout
        oval(-33, -6, 13, 12, ink)
        oval(-31, -4, 9, 8, 0xB47A46)
        oval(-29, -3, 6, 6, 0xFAE9BC)
        poly([(-14,0),(-9,0),(-6,-4),(-2,-4),(1,-2),(1,0),(-4,-1),(-9,6),(-15,7)], ink)
        poly([(-13,2),(-8,1),(-5,-3),(-2,-3),(-5,-2),(-9,4),(-14,5)], glaze)
        poly([(-24,-7),(-13,-7),(-9,5),(-11,9),(-26,9),(-28,6)], ink)
        poly([(-23,-5),(-14,-5),(-11,5),(-12,7),(-25,7),(-26,5)], glaze)
        rect(-22,-4,7,1,shine)
        rect(-24,0,2,5,shine)
        rect(-23,-2,2,3,shine)
        rect(-14,2,2,4,0x488173)
        rect(-25,6,13,1,0x488173)
        rect(-25,-8,13,3,ink)
        rect(-24,-7,11,1,shine)
        rect(-21,-11,5,3,0x644530)
        rect(-20,-11,3,2,0xF0B468)
        g.restoreGState()
        if (3...16).contains(frame) {
            let top = frame == 16 ? 90 : 85
            let bottom = frame == 3 ? 91 : 98
            rect(49, top, 2, bottom - top, 0x703D29)
            rect(49, top + frame % 3, 1, 4, 0xC97F45)
            if frame > 4 {
                rect(46, 95 - frame % 2, 1, 1, 0xB67744)
                rect(53, 94 + frame % 2, 1, 2, 0xC78449)
            }
        }
    }

    func coffee(cup: BrewCup, drink: CoffeePicture, marks: Int, frame: Int) {
        let outline: Int, glaze: Int, light: Int
        switch cup {
        case .clay: (outline, glaze, light) = (0x713E34, 0xC46247, 0xF4AC7D)
        case .mint: (outline, glaze, light) = (0x255750, 0x4E9683, 0xA9D9B8)
        case .midnight: (outline, glaze, light) = (0x243552, 0x405E92, 0x99BED7)
        }
        oval(34, 115, 33, 9, outline)
        oval(35, 115, 31, 7, glaze)
        oval(36, 115, 29, 4, light)
        // The four lights sit on the front edge, well below the liquid.
        for index in 0..<4 {
            let x = 39 + index * 6
            rect(x, 119, 5, 3, outline)
            if index < marks {
                rect(x, 119, 5, 3, 0xFFCC57)
                rect(x, 119, 5, 1, 0xFFF5BE)
            }
        }

        // Construct the handle in strokes so that its hole stays click-through.
        rect(58, 101, 8, 3, outline)
        rect(64, 103, 4, 8, outline)
        rect(58, 110, 8, 3, outline)
        rect(59, 102, 6, 2, glaze)
        rect(65, 103, 2, 7, glaze)
        rect(60, 110, 5, 2, glaze)
        rect(61, 102, 3, 1, light)

        rect(39, 98, 22, 17, outline)
        rect(40, 115, 20, 2, outline)
        rect(42, 117, 16, 1, outline)
        rect(40, 100, 20, 14, glaze)
        rect(41, 114, 18, 2, glaze)
        rect(43, 116, 14, 1, light)
        rect(38, 97, 24, 3, outline)
        rect(39, 98, 22, 1, light)
        rect(41, 100, 1, 14, light)
        rect(43, 101, 14, 12, 0xF9EBCF)
        rect(55, 101, 2, 12, 0xE9D5AE)

        let depth = drink.pour.map { min(12, max(0, $0 - 4)) } ?? drink.depth
        let top = 113 - depth
        oval(38, 95, 24, 6, outline)
        oval(39, 96, 22, 4, drink.highlighted ? 0xFFF7CF : light)
        oval(41, 97, 18, 2, depth >= 11 ? 0x71402D : 0xF9EBCF)
        if drink.highlighted { rect(42, 95, 12, 1, 0xFFF7CF) }
        if depth > 0 {
            rect(43, top, 14, depth, 0x633524)
            if depth > 1 {
                rect(44, top, 11, depth - 1, 0x8B4C30)
                rect(44, top + 1, 1, 1, 0xF7DBA5)
            }
            rect(43, top, 14, 1, depth == 1 ? 0x874125 : 0xE9A962)
            if depth >= 8 {
                rect(44, top, 12, 1, 0xFFDFAB)
                rect(46 + frame % 3, top + 1, 4, 1, 0xE9A962)
                if depth >= 10 {
                    rect(47, top + 3, 2, 2, 0xFFF0D0)
                    rect(51, top + 3, 2, 2, 0xFFF0D0)
                    rect(47, top + 5, 6, 1, 0xFFF0D0)
                    rect(48, top + 6, 4, 1, 0xFFF0D0)
                    rect(49, top + 7, 2, 1, 0xFFF0D0)
                }
            }
        } else if drink.grounds {
            rect(44, 112, 8, 1, 0xB88154)
            rect(54, 111, 1, 1, 0xB88154)
        }
        if let phase = drink.pour {
            pour(phase)
        } else if drink.steam > 0 {
            for i in 0..<drink.steam {
                let offset = (frame + 2 * i) % 3
                let x = (drink.steam == 1 ? 49 : 45 + 8 * i)
                let w = drink.steam
                rect(x, 90 - offset, w, 4, 0xCAAA8C)
                rect(x - 1, 87 - offset, w, 4, 0xE0BC97)
                if depth > 6 {
                    rect(x, 84 - offset, w, 3, 0xEDCCA7)
                    rect(x, 84 - offset, w, 1, 0xFFF2D9)
                }
            }
        }
    }

    func headphones(resting: Bool) {
        let y = resting ? 104 : 96
        let ink = 0x293C40, teal = 0x407578, mint = 0x91D6BF
        // Leave the triangular ears visible inside the padded headband.
        rect(78, y-11, 13, 4, ink)
        rect(78, y-10, 13, 1, mint)
        rect(78, y-9, 13, 1, teal)
        for side in [-1, 1] {
            func band(_ offset: Int, _ dy: Int, _ w: Int, _ h: Int, _ color: Int) {
                rect(side < 0 ? 85 - offset - w : 84 + offset, y + dy, w, h, color)
            }
            band(7, -10, 4, 4, ink)
            band(10, -8, 3, 4, ink)
            band(12, -6, 3, 10, ink)
            band(7, -9, 3, 1, mint)
            band(10, -7, 2, 1, mint)
            band(13, -5, 1, 7, teal)
            band(13, -2, 1, 2, 0xFAD991)
            band(10, 1, 6, 11, ink)
            band(9, 3, 8, 7, ink)
            band(11, 2, 4, 9, teal)
            band(12, 3, 4, 6, mint)
            band(13, 4, 2, 4, 0xFFF1BF)
            band(10, 4, 1, 5, 0x506269)
        }
    }

    // Decorative notes share the existing six animation frames. Only the
    // headphones participate in the hit mask, so notes never intercept clicks.
    func notes(_ frame: Int, pose: CatPose) {
        func note(_ x: Int, _ y: Int, paired: Bool, color: Int) {
            func glyph(_ dx: Int, _ dy: Int, _ shade: Int) {
                let a = x + dx, b = y + dy
                oval(a, b+7, 5, 4, shade)
                rect(a+3, b+1, 2, 8, shade)
                if paired {
                    rect(a+4, b+1, 4, 2, shade)
                    rect(a+7, b, 5, 2, shade)
                    rect(a+10, b, 2, 8, shade)
                    oval(a+7, b+6, 5, 4, shade)
                } else {
                    rect(a+5, b+2, 2, 2, shade)
                    rect(a+7, b+3, 1, 2, shade)
                }
            }
            for (dx, dy) in [(-1,0), (1,0), (0,-1), (0,1)] { glyph(dx, dy, 0x39434C) }
            glyph(0, 0, color)
        }
        let step = frame % 6
        let drift = [0, 1, 2, 2, 1, 0]
        if pose != .paused && pose != .due {
            note(104 + drift[step], 86 - 2 * drift[step], paired: true, color: 0xFFD47C)
        }
        note(120 + drift[(step+2)%6], 78 + 2 * drift[step], paired: false, color: 0x92E4CD)
    }

    func charm(_ item: BrewCharm, resting: Bool) {
        let y = resting ? 104 : 96
        switch item {
        case .none: break
        case .scarf:
            let k = resting ? 113 : 108
            poly([(91, k), (103, k - 3), (109, k + 2), (102, k + 2), (105, k + 6),
                  (95, k + 3), (91, k + 4)], 0x873C38)
            poly([(93, k), (103, k - 2), (106, k + 1), (99, k + 1), (102, k + 4),
                  (96, k + 2), (93, k + 3)], 0xDC624D)
            rect(92, k, 4, 3, 0xEF7753)
            rect(92, k, 3, 1, 0xFFC39B)
        case .flower:
            oval(95, y + 2, 6, 3, 0x46755F)
            for (x, dy) in [(92, -4), (95, -1), (92, 2), (89, -1)] {
                oval(x, y + dy, 5, 5, 0xA64B54)
                oval(x, y + dy, 5, 4, 0xFFB4A6)
            }
            oval(92, y - 1, 5, 4, 0xCC733D)
            oval(93, y - 1, 3, 3, 0xFFDA77)
        case .star:
            poly([(95,y-6), (97,y-1), (102,y-1), (98,y+3), (100,y+8),
                  (95,y+5), (90,y+8), (92,y+3), (88,y-1), (93,y-1)], 0x926028)
            poly([(95,y-4), (96,y), (100,y), (97,y+2), (98,y+6),
                  (95,y+4), (92,y+6), (93,y+2), (90,y), (94,y)], 0xFFCC53)
            rect(94, y, 2, 2, 0xFFF4C6)
        }
    }
}
#endif

enum CatPose: Equatable {
    case waiting, accompany, working, focus, paused, due, finished, pet, growth
    var caption: String {
        switch self {
        case .waiting: return tr("在窗边等你", "Waiting by the window")
        case .accompany: return tr("在桌边陪你办公", "Keeping you company")
        case .working: return tr("趴在地毯上陪你专注", "Settling in while you focus")
        case .focus: return tr("坐直了盯着你冲刺", "Sitting up for the final stretch")
        case .paused: return tr("抬起头，等你回来", "Waiting for you to return")
        case .due: return tr("已到时，准备收工", "Time is up")
        case .finished: return tr("轻轻蹭了蹭你的手", "Nuzzling your hand")
        case .pet: return tr("被轻轻摸了摸", "Enjoying a pat")
        case .growth: return tr("又长大了一点", "Growing a little more")
        }
    }
}

enum StudioPicture {
    static func draw(_ context: CGContext, size: CGSize, coat: Coat, theme: RoomTheme,
                                 growth: Int, pose: CatPose, frame: Int, closeUp: Bool) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(false)
        if closeUp {
            // Frame the whole cat, including the tip of its tail and the space above its ears.
            context.scaleBy(x: size.width/112, y: size.height/61)
            context.translateBy(x: -40, y: -73)
        } else { context.scaleBy(x: size.width/240, y: size.height/146) }
        let p = Pixels(g: context, theme: theme)
        p.room(growth: growth)
        p.cat(coat: coat, resting: pose == .working, frame: frame,
              pleased: pose == .finished || pose == .pet || pose == .growth, alert: pose == .focus)
        if pose == .due {
            p.rect(105,85,2,4,0xF8E6B0)
            p.rect(104,86,4,2,0xF8E6B0)
        }
        if pose == .paused {
            p.rect(106,87,2,4,0x6D7C68)
            p.rect(110,87,2,4,0x6D7C68)
        }
    }

    #if os(macOS)
    /// The standalone companion is framed in room coordinates x 10..<135, y 55..<127.
    /// Desktop accessories are intentionally excluded from the scene photo renderer.
    enum PetPicture {
        static func draw(_ context: CGContext, size: CGSize, art: BrewFrame, sky: DeskSky? = nil, notes: Int? = nil) {
            context.saveGState()
            defer { context.restoreGState() }
            context.setShouldAntialias(false)
            context.scaleBy(x: size.width / 125, y: size.height / 72)
            context.translateBy(x: -10, y: -55)
            let p = Pixels(g: context, theme: art.decor.contains(.dusk) ? .dusk : .daylight)
            // Only live views pass a sky. Pointer masks, calendar snapshots
            // and saved pictures retain their original geometry and pixels.
            if let sky { p.sky(sky) }
            let frame = art.frame
            let drink = art.coffee
            let greeting = drink.reaction
            let stretch = greeting == .morning
            let watch = greeting != nil || drink.highlighted
            let sleepy = greeting == .night
            let resting = sleepy || (art.pose == .working && !watch)
            p.oval(50, 113, 78, 10, 0x8F7B60)
            p.oval(54, 114, 70, 8, 0xB98F6B)
            p.pawRoom(art)
            p.plant(x: 20, base: 118, stage: art.growth)
            // Keep the ears, headphones and collar together when the cat leans in.
            let lean = drink.cozy ? -4 : watch ? -2 : 0
            context.saveGState()
            context.translateBy(x: CGFloat(lean), y: 0)
            p.cat(coat: art.coat, resting: resting, frame: frame,
                  pleased: art.pose == .finished || art.pose == .pet || art.pose == .growth,
                  alert: art.pose == .focus && !sleepy, headphones: art.listening,
                  looking: watch && !sleepy, stretch: stretch, liftHead: greeting == .afternoon)
            if stretch {
                let reach = min(5, (drink.pour ?? 20) / 3)
                p.oval(76 - reach, 116, 12 + reach, 4, 0xF1DDB5)
                p.oval(87 - reach, 117, 13 + reach, 3, 0xFBE5B9)
            }
            context.restoreGState()
            // Stretch toward the first print with both forepaws, then settle
            // back on the mat when the saved-session pose ends.
            if art.dailyStage == 2 && (art.pose == .growth || art.pose == .finished) {
                let reach = frame % 3
                p.oval(71 - reach, 114, 16 + reach, 4, 0xF1DDB5)
                p.oval(76 - reach, 117, 14 + reach, 3, 0xFBE5B9)
                p.rect(73 - reach, 116, 1, 2, 0xBA946E)
                p.rect(78 - reach, 118, 1, 2, 0xBA946E)
            }
            p.pawKeepsakes(art)
            context.saveGState()
            context.translateBy(x: CGFloat(lean), y: greeting == .afternoon ? -2 : 0)
            if art.listening {
                p.headphones(resting: resting)
                if let notes { p.notes(notes, pose: art.pose) }
            }
            p.charm(art.charm, resting: resting)
            context.restoreGState()
            p.coffee(cup: art.cup, drink: drink, marks: art.level, frame: frame)
            switch art.pose {
            case .due:
                p.rect(105, 85, 2, 4, 0xF8E6B0)
                p.rect(104, 86, 4, 2, 0xF8E6B0)
            case .paused:
                p.oval(101, 81, 16, 13, 0x466052)
                p.rect(105, 84, 3, 7, 0xFFF4CC)
                p.rect(110, 84, 3, 7, 0xFFF4CC)
            case .pet:
                let dy = frame % 3
                p.poly([(96, 80 - dy), (98, 80 - dy), (99, 82 - dy), (100, 80 - dy), (102, 80 - dy),
                        (102, 83 - dy), (99, 87 - dy), (96, 83 - dy)], 0xC96F52)
            case .growth:
                for (i, s) in [(63, 83), (125, 79), (90, 72), (34, 95)].enumerated() where (i + frame) % 3 != 0 {
                    p.rect(s.0 - 1, s.1, 3, 1, 0xF8E6B0)
                    p.rect(s.0, s.1 - 1, 1, 3, 0xF8E6B0)
                }
            case .focus:
                p.rect(64, 86, 2, 2, 0xD9C9A0)
                p.rect(59, 91, 2, 2, 0xD9C9A0)
            case .accompany:
                // A pencil beside the paw distinguishes desk work from idle waiting.
                if art.level == 0 && art.dailyStage == 0 {
                    p.rect(70, 119, 15, 3, 0x88523E)
                    p.rect(72, 119, 10, 2, 0xE4AA54)
                    p.rect(82, 119, 2, 2, 0xEE9E8B)
                    p.rect(69, 120, 2, 1, 0x4E4438)
                }
            case .waiting, .working, .finished:
                break
            }
        }
    }
    #endif

    static func png(_ scene: SessionScene) throws -> Data {
        let width = 480, height = 292
        guard let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                 bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        cg.translateBy(x: 0,y: CGFloat(height))
        cg.scaleBy(x: 1,y: -1)
        draw(cg, size: CGSize(width: width, height: height), coat: scene.coat, theme: scene.theme,
             growth: scene.previousPhotos + 1, pose: .finished, frame: 0, closeUp: false)
        let bytes = NSMutableData()
        guard let image = cg.makeImage(),
              let output = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
        return bytes as Data
    }
}

struct StudioArt: View {
    var coat: Coat
    var theme: RoomTheme = .daylight
    var pose: CatPose = .waiting
    var growth = 0
    var motion = true
    var closeUp = false
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) var scenePhase
    @State private var visible = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    static func isAnimated(motion: Bool, reduceMotion: Bool, visible: Bool) -> Bool {
        motion && !reduceMotion && visible
    }
    static func frame(at date: Date, animated: Bool) -> Int {
        animated ? Int(date.timeIntervalSince1970 / 0.8) % 6 : 0
    }
    var body: some View {
        #if os(macOS)
        let animated = Self.isAnimated(motion: motion, reduceMotion: reduceMotion, visible: visible)
        #else
        let animated = Self.isAnimated(motion: motion, reduceMotion: reduceMotion, visible: scenePhase == .active)
        #endif
        TimelineView(.animation(minimumInterval: lowPower ? 3 : 0.8, paused: !animated)) { tick in
            Canvas { context, size in
                context.withCGContext { cg in
                    StudioPicture.draw(cg, size: size, coat: coat, theme: theme, growth: growth,
                                       pose: pose, frame: Self.frame(at: tick.date, animated: animated), closeUp: closeUp)
                }
            }
        }
        .aspectRatio(closeUp ? 112.0/61 : 240.0/146, contentMode: .fit)
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        #if os(macOS)
        .background(VisibilityProbe(visible: $visible))
        #endif
        .accessibilityLabel(tr("猫咪" + pose.caption + "，已留下 \(growth) 张相片",
                               "Cat · " + pose.caption + (growth == 1 ? " · 1 photo" : " · \(growth) photos")))
    }
}

#if os(macOS)
private struct VisibilityProbe: NSViewRepresentable {
    @Binding var visible: Bool
    final class Probe: NSView {
        var report: ((Bool) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                    name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            refresh()
        }
        @objc func refresh() {
            let value = window?.occlusionState.contains(.visible) == true
            DispatchQueue.main.async { [weak self] in self?.report?(value) }
        }
        deinit { NotificationCenter.default.removeObserver(self) }
    }
    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.report = { value in if visible != value { visible = value } }
        return probe
    }
    func updateNSView(_ view: Probe, context: Context) {}
}
#endif
