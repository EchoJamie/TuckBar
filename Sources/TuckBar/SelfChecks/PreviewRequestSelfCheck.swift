import AppKit

/// Callback fixtures only: no screen capture, permissions, or process control.
enum PreviewRequestSelfCheck {
    @MainActor static func run() async -> Int {
        var passed = 0
        func check(_ value: @autoclosure () -> Bool, _ label: String) {
            guard value() else { fputs("FAIL: \(label)\n", stderr); exit(1) }
            passed += 1; print("PASS: \(label)")
        }
        do {
            let value = try await PreviewRequest<Int>.value { $0(7, nil) }
            check(value == 7, "正常截图回调返回结果")
        } catch { check(false, "正常回调不应失败：\(error)") }

        var late: ((Int?, Error?) -> Void)?
        do {
            _ = try await PreviewRequest<Int>.value(timeout: 10_000_000) { late = $0 }
            check(false, "无响应服务不能永久占用刷新")
        } catch PreviewFailure.timedOut { check(true, "捕获服务没有回调时主动结束等待") }
        catch { check(false, "未响应应报告超时：\(error)") }
        late?(42, nil)
        late?(43, nil)
        await Task.yield()
        do {
            let value = try await PreviewRequest<Int>.value { $0(8, nil) }
            check(value == 8, "超时后的迟到及重复回调不影响下一次刷新")
        } catch { check(false, "超时后应可继续读取：\(error)") }

        var pending: ((Int?, Error?) -> Void)?
        let cancelled = Task { @MainActor in
            try await PreviewRequest<Int>.value { pending = $0 }
        }
        for _ in 0..<100 where pending == nil { await Task.yield() }
        check(pending != nil, "取消用例已进入外部服务等待")
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            check(false, "取消不能报告读取成功")
        } catch is CancellationError { check(true, "取消立即结束等待，不依赖外部回调") }
        catch { check(false, "取消应保留取消语义：\(error)") }
        pending?(99, nil)
        await Task.yield()

        do {
            _ = try await PreviewRequest<Int>.value { $0(nil, nil) }
            check(false, "空回调不能伪报图像读取成功")
        } catch PreviewFailure.unavailable { check(true, "空回调结束等待并报告图像不可用") }
        catch { check(false, "空回调应报告不可用：\(error)") }
        do {
            _ = try await PreviewRequest<Int>.value { $0(nil, PreviewFailure.permission) }
            check(false, "服务错误不能转成成功")
        } catch PreviewFailure.permission { check(true, "外部读取失败透传并结束等待") }
        catch { check(false, "应保留服务返回的错误：\(error)") }
        return passed
    }
}
