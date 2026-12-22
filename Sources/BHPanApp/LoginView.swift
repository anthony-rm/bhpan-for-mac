import SwiftUI

struct LoginView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("bhpan")
                .font(.system(size: 28, weight: .semibold))
            TextField("学号", text: $model.loginAccount)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
                .disabled(model.loginBusy)
            SecureField("密码", text: $model.loginPassword)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
                .disabled(model.loginBusy)
                .onSubmit {
                    Task { await model.submitPasswordLogin() }
                }
            HStack(spacing: 12) {
                Button("登录") {
                    Task { await model.submitPasswordLogin() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.loginAccount.trimmingCharacters(in: .whitespaces).isEmpty || model.loginPassword.isEmpty || model.loginBusy)
                Button("浏览器登录") {
                    Task { await model.submitBrowserLogin() }
                }
                .disabled(model.loginBusy)
                if model.loginBusy {
                    ProgressView().controlSize(.small)
                }
            }
            if let message = model.loginMessage {
                Text(message)
                    .font(.callout)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(24)
        .frame(width: 420, height: 240, alignment: .topLeading)
    }
}
