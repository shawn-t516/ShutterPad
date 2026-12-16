import Foundation

enum FocusGrid {
    static func cells(luma: [UInt8], width: Int, height: Int) -> [Int] {
        let cols = 11, rows = 7, center = 38, limit = 8
        let (pixelCount, overflow) = width.multipliedReportingOverflow(by: height)
        guard width >= cols, height >= rows, !overflow, luma.count == pixelCount else { return [] }
        var candidates: [(index: Int, row: Int, col: Int, score: Double)] = []
        var maxScore = 0.0

        for row in 0..<rows {
            let y0 = row * height / rows, y1 = (row + 1) * height / rows
            for col in 0..<cols {
                let index = row * cols + col
                if index == center { continue }
                let x0 = col * width / cols, x1 = (col + 1) * width / cols
                var sum = 0, peak = 0
                for y in y0..<y1 {
                    let rowOff = y * width, upOff = max(y - 1, 0) * width, dnOff = min(y + 1, height - 1) * width
                    for x in x0..<x1 {
                        let p = Int(luma[rowOff + x])
                        let gx = max(abs(p - Int(luma[rowOff + max(x - 1, 0)])), abs(p - Int(luma[rowOff + min(x + 1, width - 1)])))
                        let gy = max(abs(p - Int(luma[upOff + x])), abs(p - Int(luma[dnOff + x])))
                        sum += gx + gy
                        peak = max(peak, max(gx, gy))
                    }
                }
                let mean = Double(sum) / Double((x1 - x0) * (y1 - y0))
                guard peak >= 18, mean >= 2.0 else { continue }
                let nx = Double(col - 5) / 5.0, ny = Double(row - 3) / 3.0
                let score = mean * (1.0 - 0.09 * (nx * nx + ny * ny))
                maxScore = max(maxScore, score)
                candidates.append((index, row, col, score))
            }
        }

        var pool = candidates.filter { $0.score >= maxScore * 0.55 }
        guard !pool.isEmpty else { return [] }

        var chosen: [(index: Int, row: Int, col: Int, score: Double)] = []
        while chosen.count < limit, !pool.isEmpty {
            var bestPos = 0, bestRank = -1.0
            for i in pool.indices {
                let c = pool[i]
                let adjacent = chosen.contains { abs($0.row - c.row) <= 1 && abs($0.col - c.col) <= 1 }
                let rank = c.score * (adjacent ? 1.25 : 1.0)
                let b = pool[bestPos]
                if rank > bestRank || (rank == bestRank && (c.score > b.score || (c.score == b.score && c.index < b.index))) {
                    bestRank = rank
                    bestPos = i
                }
            }
            chosen.append(pool.remove(at: bestPos))
        }

        return chosen.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }.map(\.index)
    }
}
