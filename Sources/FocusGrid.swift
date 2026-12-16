import CoreGraphics
import Foundation

enum FocusGrid {
    static let cols = 17
    static let rows = 11
    static let limit = 8
    static let sampleSize = CGSize(width: 176, height: 112)
    static let pitch: CGFloat = 10
    static let squareSize: CGFloat = 7
    static let fallbackSize: CGFloat = 10
    static let gridOrigin = CGPoint(
        x: (sampleSize.width - CGFloat(cols) * pitch) / 2,
        y: (sampleSize.height - CGFloat(rows) * pitch) / 2
    )

    struct Placement: Equatable {
        let panelFrame: CGRect
        let sampleRect: CGRect
        let sourceRect: CGRect
        let focusPoint: CGPoint
        let cursorInPanel: CGPoint
        let sampleOriginInPanel: CGPoint
    }

    static func containsInclusive(_ rect: CGRect, point: CGPoint) -> Bool {
        rect.width > 0 && rect.height > 0 &&
            point.x >= rect.minX && point.x <= rect.maxX &&
            point.y >= rect.minY && point.y <= rect.maxY
    }

    static func displayIndex(for point: CGPoint, in frames: [CGRect]) -> Int? {
        frames.firstIndex { $0.contains(point) }
            ?? frames.firstIndex { containsInclusive($0, point: point) }
    }

    static func placement(cursor: CGPoint, in area: CGRect, screen: CGRect,
                          previousSampleOrigin: CGPoint? = nil) -> Placement? {
        guard area.width >= sampleSize.width, area.height >= sampleSize.height,
              screen.width >= sampleSize.width, screen.height >= sampleSize.height,
              cursor.x.isFinite, cursor.y.isFinite else { return nil }
        let clamped = CGPoint(
            x: min(max(cursor.x, area.minX), area.maxX),
            y: min(max(cursor.y, area.minY), area.maxY)
        )
        let idealOrigin = CGPoint(
            x: min(max((clamped.x - sampleSize.width / 2).rounded(), area.minX), area.maxX - sampleSize.width),
            y: min(max((clamped.y - sampleSize.height / 2).rounded(), area.minY), area.maxY - sampleSize.height)
        )
        let sampleOrigin: CGPoint
        if let prev = previousSampleOrigin,
           prev.x >= area.minX, prev.x <= area.maxX - sampleSize.width,
           prev.y >= area.minY, prev.y <= area.maxY - sampleSize.height,
           abs(idealOrigin.x - prev.x) <= pitch, abs(idealOrigin.y - prev.y) <= pitch {
            sampleOrigin = prev
        } else {
            sampleOrigin = idealOrigin
        }
        let sampleRect = CGRect(origin: sampleOrigin, size: sampleSize)
        let sourceRect = CGRect(
            x: min(max(sampleRect.minX - screen.minX, 0), screen.width - sampleSize.width),
            y: min(max(screen.maxY - sampleRect.maxY, 0), screen.height - sampleSize.height),
            width: sampleSize.width,
            height: sampleSize.height
        )
        let focusPoint = CGPoint(
            x: (clamped.x - sampleRect.minX) / sampleRect.width,
            y: 1 - (clamped.y - sampleRect.minY) / sampleRect.height
        )
        return Placement(
            panelFrame: area,
            sampleRect: sampleRect,
            sourceRect: sourceRect,
            focusPoint: focusPoint,
            cursorInPanel: CGPoint(x: clamped.x - area.minX, y: clamped.y - area.minY),
            sampleOriginInPanel: CGPoint(x: sampleRect.minX - area.minX, y: sampleRect.minY - area.minY)
        )
    }

    static func rects(for cells: [Int], in placement: Placement) -> [CGRect] {
        if cells.isEmpty {
            let pad: CGFloat = 2
            let maxX = max(pad, placement.panelFrame.width - fallbackSize - pad)
            let maxY = max(pad, placement.panelFrame.height - fallbackSize - pad)
            let x = min(maxX, max(pad, (placement.cursorInPanel.x - fallbackSize / 2).rounded()))
            let y = min(maxY, max(pad, (placement.cursorInPanel.y - fallbackSize / 2).rounded()))
            return [CGRect(x: x, y: y, width: fallbackSize, height: fallbackSize)]
        }
        let inset = (pitch - squareSize) / 2
        return cells.compactMap { cell in
            guard cell >= 0 && cell < cols * rows else { return nil }
            let col = cell % cols
            let row = cell / cols
            return CGRect(
                x: placement.sampleOriginInPanel.x + gridOrigin.x + CGFloat(col) * pitch + inset,
                y: placement.sampleOriginInPanel.y + gridOrigin.y + CGFloat(rows - 1 - row) * pitch + inset,
                width: squareSize,
                height: squareSize
            )
        }
    }

    static func cells(luma: [UInt8], width: Int, height: Int, focus: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> [Int] {
        let (pixelCount, overflow) = width.multipliedReportingOverflow(by: height)
        guard width >= cols, height >= rows, !overflow, luma.count == pixelCount else { return [] }

        let fx = focus.x.isFinite ? min(max(Double(focus.x), 0), 1) : 0.5
        let fy = focus.y.isFinite ? min(max(Double(focus.y), 0), 1) : 0.5
        let cursorCol = fx * Double(cols)
        let cursorRow = fy * Double(rows)
        let minMean = 2.5
        let minPeak = 18
        let maxSpan = 2

        struct Cell {
            let index: Int
            let row: Int
            let col: Int
            let contrast: Double
            let d2: Double
            let weight: Double

            func rank(touches: Int = 0) -> (Double, Double, Double) {
                (contrast * weight * (1 + 0.14 * Double(touches)), -d2, contrast)
            }
        }

        var grid = [Cell?](repeating: nil, count: cols * rows)
        var seed: Cell?
        var bestSeedRank = (-1.0, 0.0, 0.0)

        for row in 0..<rows {
            let y0 = row * height / rows, y1 = (row + 1) * height / rows
            for col in 0..<cols {
                let x0 = col * width / cols, x1 = (col + 1) * width / cols
                var sum = 0, peak = 0
                for y in y0..<y1 {
                    let rowOff = y * width
                    let upOff = max(y - 1, 0) * width
                    let dnOff = min(y + 1, height - 1) * width
                    for x in x0..<x1 {
                        let p = Int(luma[rowOff + x])
                        let gx = max(abs(p - Int(luma[rowOff + max(x - 1, 0)])),
                                     abs(p - Int(luma[rowOff + min(x + 1, width - 1)])))
                        let gy = max(abs(p - Int(luma[upOff + x])),
                                     abs(p - Int(luma[dnOff + x])))
                        let edge = max(gx, gy)
                        sum += edge
                        if edge > peak { peak = edge }
                    }
                }
                let mean = Double(sum) / Double((x1 - x0) * (y1 - y0))
                guard peak >= minPeak, mean >= minMean else { continue }
                let dx = Double(col) + 0.5 - cursorCol
                let dy = Double(row) + 0.5 - cursorRow
                let d2 = dx * dx + dy * dy
                let weight = exp(-d2 / 18.0)
                let index = row * cols + col
                let cell = Cell(index: index, row: row, col: col, contrast: mean, d2: d2, weight: weight)
                grid[index] = cell
                let rank = cell.rank()
                if rank > bestSeedRank {
                    bestSeedRank = rank
                    seed = cell
                }
            }
        }

        guard let root = seed else { return [] }
        let threshold = max(minMean, root.contrast * 0.38)
        var chosen = [root]
        grid[root.index] = nil
        let rMin = max(0, root.row - maxSpan), rMax = min(rows - 1, root.row + maxSpan)
        let cMin = max(0, root.col - maxSpan), cMax = min(cols - 1, root.col + maxSpan)
        while chosen.count < limit {
            var best: Cell?
            var bestRank = (-1.0, 0.0, 0.0)
            for row in rMin...rMax {
                for col in cMin...cMax {
                    let index = row * cols + col
                    guard let candidate = grid[index], candidate.contrast >= threshold else { continue }
                    var connected = false
                    var cardinalTouches = 0
                    for picked in chosen {
                        let dr = abs(picked.row - row), dc = abs(picked.col - col)
                        if dr <= 1 && dc <= 1 {
                            connected = true
                            if dr + dc == 1 { cardinalTouches += 1 }
                        }
                    }
                    guard connected else { continue }
                    let rank = candidate.rank(touches: cardinalTouches)
                    if rank > bestRank {
                        bestRank = rank
                        best = candidate
                    }
                }
            }
            guard let next = best else { break }
            grid[next.index] = nil
            chosen.append(next)
        }

        return chosen.map(\.index).sorted()
    }
}
