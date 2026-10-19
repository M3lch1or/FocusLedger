import Combine

@MainActor
final class PageNavigation: ObservableObject {
    @Published var selectedPage: AppModel.Page = .timer
}
