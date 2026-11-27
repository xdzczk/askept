import Foundation

/// Readable sample material with no addresses, accounts, or actual property photos.
enum DemoEvidence {
    static let files: [Data] = [
        pdf("Service visit", ["Siltums service team - 2 April 2025", "Checked HRV, air conditioner, and extractor.", "Total EUR 186.00"]),
        pdf("HRV manual", ["ComfoAir Q350", "Switch the unit off before opening the filter housing.", "Check both filters at each service."]),
        pdf("Air conditioner manual", ["Indoor and outdoor units", "Use the installer instructions for annual servicing."]),
        image(red: 154, green: 108, blue: 71),
        image(red: 179, green: 191, blue: 183),
        pdf("Oven warranty", ["Provider: Bosch", "Coverage: parts only.", "Ends 15 December 2026."]),
        pdf("Window specification", ["Finish: white", "Refer to the property record for the installation history."]),
        pdf("Softener invoice", ["Date recorded as 2023.", "Supply and installation of one water softener."]),
        image(red: 80, green: 101, blue: 132),
        pdf("Dishwasher manual", ["Keep the model and serial number in the property record.", "Clean the filter as described by the manufacturer."]),
    ]

    private static func pdf(_ title: String, _ lines: [String]) -> Data {
        let text = [
            "BT /F1 24 Tf 48 732 Td (\(title)) Tj", "/F1 12 Tf 0 -34 Td (AsKept fictional sample) Tj",
        ] + lines.map { "0 -24 Td (\($0)) Tj" } + ["ET"]
        let stream = text.joined(separator: "\n") + "\n"
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Length \(stream.utf8.count) >>\nstream\n\(stream)endstream",
        ]
        var file = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = file.utf8.count
        file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets {
            let number = String(offset)
            file += String(repeating: "0", count: 10 - number.count) + number + " 00000 n \n"
        }
        file += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return Data(file.utf8)
    }

    /// An uncompressed 24-bit bitmap. The stripes mark these as sample illustrations.
    private static func image(red: UInt8, green: UInt8, blue: UInt8) -> Data {
        let width = 120
        let height = 80
        let size = width * height * 3
        var file = Data([0x42, 0x4D])
        func append(_ integer: UInt32) {
            var littleEndian = integer.littleEndian
            withUnsafeBytes(of: &littleEndian) { file.append(contentsOf: $0) }
        }
        append(UInt32(size + 54)) // file size
        append(0)
        append(54) // pixel offset
        append(40) // bitmap header size
        append(UInt32(width))
        append(UInt32(height))
        file.append(contentsOf: [1, 0, 24, 0]) // one plane, 24 bits per pixel
        append(0)
        append(UInt32(size))
        for _ in 0..<4 { append(0) }
        for y in 0..<height {
            for x in 0..<width {
                let lightStripe = (x + y / 2) % 30 >= 4
                file.append(contentsOf: lightStripe ? [blue, green, red] : [blue / 2, green / 2, red / 2])
            }
        }
        return file
    }
}
