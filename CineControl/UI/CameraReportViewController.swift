import UIKit

/// Camera Report / Take Logger modal showing every recorded take, circle-take stars, markers, and CSV export.
final class CameraReportViewController: UIViewController {

    var takes: [TakeLogEntry] = []
    var onClear: (() -> Void)?

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let titleLabel = UILabel()

    override var preferredStatusBarStyle: UIStatusBarStyle { return .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MonitorPalette.background
        setupUI()
    }

    private func setupUI() {
        titleLabel.text = "CAMERA REPORT  (\(takes.count))"
        titleLabel.font = MonitorPalette.monoFont(size: 15, weight: .bold)
        titleLabel.textColor = MonitorPalette.textPrimary

        let clearBtn = UIButton(type: .system)
        clearBtn.setTitle("Clear", for: .normal)
        clearBtn.titleLabel?.font = MonitorPalette.monoFont(size: 12, weight: .bold)
        clearBtn.setTitleColor(MonitorPalette.accentRed, for: .normal)
        clearBtn.addTarget(self, action: #selector(clearTapped), for: .touchUpInside)

        let exportBtn = UIButton(type: .system)
        exportBtn.setTitle("Export CSV", for: .normal)
        exportBtn.titleLabel?.font = MonitorPalette.monoFont(size: 12, weight: .bold)
        exportBtn.setTitleColor(MonitorPalette.accentCyan, for: .normal)
        exportBtn.addTarget(self, action: #selector(exportCSV), for: .touchUpInside)

        let closeBtn = UIButton(type: .system)
        closeBtn.setTitle("Done", for: .normal)
        closeBtn.titleLabel?.font = MonitorPalette.monoFont(size: 13, weight: .bold)
        closeBtn.setTitleColor(MonitorPalette.accentAmber, for: .normal)
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        let rightStack = UIStackView(arrangedSubviews: [clearBtn, exportBtn, closeBtn])
        rightStack.axis = .horizontal
        rightStack.spacing = 12

        let header = UIStackView(arrangedSubviews: [titleLabel, rightStack])
        header.axis = .horizontal
        header.distribution = .equalSpacing
        header.alignment = .center
        header.translatesAutoresizingMaskIntoConstraints = false

        tableView.backgroundColor = MonitorPalette.background
        tableView.separatorColor = MonitorPalette.border
        tableView.dataSource = self
        tableView.rowHeight = 68
        tableView.tableFooterView = UIView()
        tableView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(header)
        view.addSubview(tableView)

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: safe.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),

            tableView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            tableView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        ])
    }

    @objc private func closeTapped() { dismiss(animated: true) }

    @objc private func clearTapped() {
        let alert = UIAlertController(title: "Clear Camera Report?", message: "This removes all logged takes from this device.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Clear", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            self.takes.removeAll()
            self.titleLabel.text = "CAMERA REPORT  (0)"
            self.tableView.reloadData()
            self.onClear?()
        })
        present(alert, animated: true)
    }

    @objc private func exportCSV() {
        var csv = "Take,GoodTake,Timestamp,Brand,Model,Duration,FPS,ISO,Shutter,Aperture,WB,Codec,Markers\n"
        for t in takes {
            let star = t.isGoodTake ? "YES" : "NO"
            csv += "\(t.takeNumber),\(star),\(t.timestamp),\(t.brand),\(t.model),\(t.formattedDuration),\(t.fps),\(t.iso),\(t.shutter),\(t.aperture),\(t.whiteBalance),\(t.codec),\(t.formattedMarkers)\n"
        }
        let vc = UIActivityViewController(activityItems: [csv], applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: 40, width: 1, height: 1)
        }
        present(vc, animated: true)
    }
}

extension CameraReportViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return takes.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "TakeCell")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "TakeCell")
        let entry = takes[takes.count - 1 - indexPath.row]
        let starPrefix = entry.isGoodTake ? "★ " : ""
        let markerSuffix = entry.markers.isEmpty ? "" : "  •  M: \(entry.formattedMarkers)"
        cell.backgroundColor = entry.isGoodTake ? MonitorPalette.accentAmber.withAlphaComponent(0.10) : MonitorPalette.surface
        cell.textLabel?.font = MonitorPalette.monoFont(size: 13, weight: .bold)
        cell.textLabel?.textColor = entry.isGoodTake ? MonitorPalette.accentAmber : MonitorPalette.textPrimary
        cell.textLabel?.text = "\(starPrefix)T\(String(format: "%02d", entry.takeNumber))  •  \(entry.brand) \(entry.model)  •  \(entry.formattedDuration)"
        cell.detailTextLabel?.font = MonitorPalette.monoFont(size: 10.5, weight: .medium)
        cell.detailTextLabel?.textColor = MonitorPalette.textMuted
        cell.detailTextLabel?.numberOfLines = 2
        cell.detailTextLabel?.text = "\(entry.timestamp)  |  \(entry.fps)  ISO \(entry.iso)  \(entry.shutter)  \(entry.aperture)  WB \(entry.whiteBalance)\(markerSuffix)"
        cell.selectionStyle = .none
        return cell
    }
}
