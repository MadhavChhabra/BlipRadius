/// The app's four places, in bar order.
class Tabs {
  static const estate = 0;
  static const apiHub = 1;
  static const changelog = 2;
  static const sources = 3;
}

/// What the API hub can show about one API.
enum HubView {
  connections('Connections', 'connections'),
  fields('Fields', 'fields'),
  check('Check a change', 'check'),
  history('History', 'history');

  final String label;
  final String slug;
  const HubView(this.label, this.slug);

  static HubView fromSlug(String? slug) =>
      values.firstWhere((v) => v.slug == slug, orElse: () => connections);
}

/// Moves to another place, optionally on one API. On the estate the API is focused; in the hub
/// [endpoint] and [field] are selected, and [check] opens the change checker.
typedef OpenFn = void Function(int index,
    {String? api, String? endpoint, String? field, bool check});

/// Where the API hub is: which API, which view of it, and what is selected inside that view.
class HubTarget {
  final String? api;
  final HubView view;
  final String? endpoint;
  final String? field;
  const HubTarget({this.api, this.view = HubView.connections, this.endpoint, this.field});

  @override
  bool operator ==(Object other) =>
      other is HubTarget &&
      other.api == api &&
      other.view == view &&
      other.endpoint == endpoint &&
      other.field == field;

  @override
  int get hashCode => Object.hash(api, view, endpoint, field);
}
