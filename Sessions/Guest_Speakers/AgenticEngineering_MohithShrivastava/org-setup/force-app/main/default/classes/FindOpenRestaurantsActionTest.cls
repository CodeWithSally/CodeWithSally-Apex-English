@IsTest
private class FindOpenRestaurantsActionTest {
  // Diner location used by every test: downtown Seattle.
  private static final Decimal DINER_LAT = 47.6062;
  private static final Decimal DINER_LNG = -122.3321;

  @TestSetup
  static void makeData() {
    Mrch_Site__c near = site('Near Noodles', 47.6100, -122.3400, true);
    Mrch_Site__c paused = site('Paused Pizza', 47.6100, -122.3400, false);
    Mrch_Site__c far = site('Far Tacos', 40.7128, -74.0060, true);
    insert new List<Mrch_Site__c>{ near, paused, far };

    List<Svc_Win__c> windows = new List<Svc_Win__c>();
    for (String day : new List<String>{ 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday' }) {
      windows.add(new Svc_Win__c(Site__c = near.Id, Wkday__c = day, Opn__c = Time.newInstance(0, 0, 0, 0), Cls__c = Time.newInstance(23, 59, 0, 0)));
    }
    insert windows;

    insert new List<Gst_Fdbk__c>{
      new Gst_Fdbk__c(Site__c = near.Id, Stars__c = 5, Cmnt__c = 'Great noodles', Is_Pub__c = true),
      new Gst_Fdbk__c(Site__c = near.Id, Stars__c = 3, Cmnt__c = 'Fine', Is_Pub__c = true),
      new Gst_Fdbk__c(Site__c = near.Id, Stars__c = 1, Cmnt__c = 'Not moderated yet', Is_Pub__c = false)
    };
  }

  @IsTest
  static void returnsOnlyLiveRestaurantsInsideTheRadius() {
    FindOpenRestaurantsAction.Output output = run(DINER_LAT, DINER_LNG, null);

    Assert.isTrue(output.isSuccess, output.message);
    Assert.areEqual(1, output.results.restaurantCount);
    Assert.areEqual('Near Noodles', output.results.items[0].name);
    Assert.areEqual('Seattle', output.results.items[0].address.substringAfter(', '));
  }

  @IsTest
  static void ratingUsesPublishedFeedbackOnly() {
    FindOpenRestaurantsAction.RestaurantItem item = run(DINER_LAT, DINER_LNG, null).results.items[0];

    Assert.areEqual('★ 4.0 · 2 reviews', item.ratingLabel);
    Assert.areNotEqual('Not moderated yet', item.latestReview);
  }

  @IsTest
  static void restaurantWithoutFeedbackSaysSo() {
    Mrch_Site__c lonely = site('Lonely Ladle', 47.6101, -122.3401, true);
    insert lonely;

    FindOpenRestaurantsAction.Output output = run(DINER_LAT, DINER_LNG, null);

    for (FindOpenRestaurantsAction.RestaurantItem item : output.results.items) {
      if (item.name == 'Lonely Ladle') {
        Assert.areEqual('No reviews yet', item.ratingLabel);
        Assert.areEqual('No hours today', item.hoursToday);
        Assert.areEqual('Closed', item.statusLabel);
        return;
      }
    }
    Assert.fail('Lonely Ladle was not returned');
  }

  @IsTest
  static void largerRadiusIncludesDistantRestaurant() {
    FindOpenRestaurantsAction.Output output = run(DINER_LAT, DINER_LNG, 5000);

    Assert.areEqual(2, output.results.restaurantCount);
  }

  @IsTest
  static void missingLocationFailsLoudly() {
    FindOpenRestaurantsAction.Output output = run(null, null, null);

    Assert.isFalse(output.isSuccess);
    Assert.isTrue(output.message.contains('city, or latitude and longitude, is required'), output.message);
    Assert.isNull(output.results);
  }

  @IsTest
  static void cityAloneFindsLiveRestaurantsWithoutDistance() {
    insert site('Denver Diner', 39.7392, -104.9903, true, 'Denver');

    FindOpenRestaurantsAction.Output output = runForCity('Seattle');

    Assert.isTrue(output.isSuccess, output.message);
    // Near Noodles and Far Tacos are both Seattle sites; the paused one and the Denver one are not returned.
    Assert.areEqual(2, output.results.restaurantCount);
    for (FindOpenRestaurantsAction.RestaurantItem item : output.results.items) {
      Assert.isNull(item.distanceLabel, 'no coordinates means no distance');
    }
  }

  @IsTest
  static void cityAndCoordinatesNarrowByBoth() {
    FindOpenRestaurantsAction.Input input = new FindOpenRestaurantsAction.Input();
    input.city = 'Seattle';
    input.latitude = DINER_LAT;
    input.longitude = DINER_LNG;

    FindOpenRestaurantsAction.Output output = FindOpenRestaurantsAction.findOpenRestaurants(
      new List<FindOpenRestaurantsAction.Input>{ input }
    )[0];

    Assert.areEqual(1, output.results.restaurantCount, 'default 10 km radius excludes Far Tacos');
    Assert.isNotNull(output.results.items[0].distanceLabel);
  }

  @IsTest
  static void cityValueIsTreatedAsDataNotQuery() {
    FindOpenRestaurantsAction.Output output = runForCity('Seattle\' OR Is_Live__c = false OR Name != \'');

    Assert.isTrue(output.isSuccess, output.message);
    Assert.areEqual(0, output.results.restaurantCount);
  }

  @IsTest
  static void isOpenHandlesNormalAndOvernightWindows() {
    Time nine = Time.newInstance(9, 0, 0, 0);
    Time twentyTwo = Time.newInstance(22, 0, 0, 0);
    Time two = Time.newInstance(2, 0, 0, 0);

    Assert.isTrue(FindOpenRestaurantsAction.isOpen(nine, twentyTwo, Time.newInstance(12, 0, 0, 0)));
    Assert.isTrue(FindOpenRestaurantsAction.isOpen(nine, twentyTwo, nine), 'opening minute is open');
    Assert.isFalse(FindOpenRestaurantsAction.isOpen(nine, twentyTwo, twentyTwo), 'closing minute is closed');
    Assert.isFalse(FindOpenRestaurantsAction.isOpen(nine, twentyTwo, Time.newInstance(23, 0, 0, 0)));
    // Opens at 22:00, closes at 02:00 the next day.
    Assert.isTrue(FindOpenRestaurantsAction.isOpen(twentyTwo, two, Time.newInstance(23, 30, 0, 0)));
    Assert.isTrue(FindOpenRestaurantsAction.isOpen(twentyTwo, two, Time.newInstance(1, 0, 0, 0)));
    Assert.isFalse(FindOpenRestaurantsAction.isOpen(twentyTwo, two, Time.newInstance(12, 0, 0, 0)));
    Assert.isFalse(FindOpenRestaurantsAction.isOpen(null, twentyTwo, nine));
  }

  private static FindOpenRestaurantsAction.Output run(Decimal lat, Decimal lng, Decimal radiusKm) {
    FindOpenRestaurantsAction.Input input = new FindOpenRestaurantsAction.Input();
    input.latitude = lat;
    input.longitude = lng;
    input.maxDistanceKm = radiusKm;
    return FindOpenRestaurantsAction.findOpenRestaurants(new List<FindOpenRestaurantsAction.Input>{ input })[0];
  }

  private static FindOpenRestaurantsAction.Output runForCity(String city) {
    FindOpenRestaurantsAction.Input input = new FindOpenRestaurantsAction.Input();
    input.city = city;
    return FindOpenRestaurantsAction.findOpenRestaurants(new List<FindOpenRestaurantsAction.Input>{ input })[0];
  }

  private static Mrch_Site__c site(String name, Decimal lat, Decimal lng, Boolean isLive) {
    return site(name, lat, lng, isLive, 'Seattle');
  }

  private static Mrch_Site__c site(String name, Decimal lat, Decimal lng, Boolean isLive, String city) {
    return new Mrch_Site__c(
      Name = name,
      Str_Addr__c = '1 Test St',
      Cty__c = city,
      Geo_Pt__Latitude__s = lat,
      Geo_Pt__Longitude__s = lng,
      Is_Live__c = isLive
    );
  }
}