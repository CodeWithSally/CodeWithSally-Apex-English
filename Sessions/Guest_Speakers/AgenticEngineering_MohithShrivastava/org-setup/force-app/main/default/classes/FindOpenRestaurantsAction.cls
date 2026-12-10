/**
 * Invocable Action that finds live restaurants near a diner, says whether each one is open
 * right now, and summarizes its rating from published guest feedback.
 *
 * Read only. Queries run in user mode, so the caller sees only what their permissions allow.
 * "Open now" uses the running user's time zone because Mrch_Site__c has no time zone field.
 */
global with sharing class FindOpenRestaurantsAction {
  private static final Integer MAX_RESULTS = 10;
  private static final Decimal DEFAULT_RADIUS_KM = 10;
  // Index matches Math.mod(days since a known Sunday, 7). 1900-01-07 was a Sunday.
  private static final List<String> WEEKDAYS = new List<String>{
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday'
  };

  /**
   * Finds restaurants near a diner
   * @param inputs List of request objects containing the diner's location
   * @return List of response objects containing the restaurants and metadata
   */
  @InvocableMethod(
    label='Find Open Restaurants'
    description='Finds live restaurants in a city, whether each is open now, and its rating from published reviews'
    category='Restaurant Finder'
  )
  global static List<Output> findOpenRestaurants(List<Input> inputs) {
    List<Output> responses = new List<Output>();

    for (Input request : inputs) {
      Output response = new Output();
      try {
        List<RestaurantItem> items = findNearby(request);
        response.isSuccess = true;
        response.results = new ResultWrapper(items);
        response.message = 'Found ' + items.size() + ' restaurants';
      } catch (Exception e) {
        response.isSuccess = false;
        response.message = 'Error finding restaurants: ' + e.getMessage();
        response.results = null;
      }

      responses.add(response);
    }

    return responses;
  }

  private static List<RestaurantItem> findNearby(Input request) {
    Boolean hasCoordinates = request.latitude != null && request.longitude != null;
    Boolean hasCity = String.isNotBlank(request.city);
    if (!hasCoordinates && !hasCity) {
      throw new IllegalArgumentException('city, or latitude and longitude, is required');
    }

    // One query for every combination. Values only ever travel as bind variables.
    List<String> filters = new List<String>{ 'Is_Live__c = TRUE', 'Is_Arch__c = FALSE' };
    Map<String, Object> binds = new Map<String, Object>();
    String orderBy = 'Name';
    Location diner = null;
    if (hasCity) {
      filters.add('Cty__c = :city');
      binds.put('city', request.city.trim());
    }
    if (hasCoordinates) {
      Double lat = (Double) request.latitude;
      Double lng = (Double) request.longitude;
      diner = Location.newInstance(lat, lng);
      String distance = 'DISTANCE(Geo_Pt__c, GEOLOCATION(:lat, :lng), \'km\')';
      filters.add(distance + ' < :maxKm');
      binds.put('lat', lat);
      binds.put('lng', lng);
      binds.put('maxKm', (Double) (request.maxDistanceKm == null ? DEFAULT_RADIUS_KM : request.maxDistanceKm));
      orderBy = distance;
    }

    List<Mrch_Site__c> sites = (List<Mrch_Site__c>) Database.queryWithBinds(
      'SELECT Id, Name, Str_Addr__c, Cty__c, Ph__c, Geo_Pt__c FROM Mrch_Site__c WHERE ' +
        String.join(filters, ' AND ') +
        ' ORDER BY ' +
        orderBy +
        ' LIMIT ' +
        MAX_RESULTS,
      binds,
      AccessLevel.USER_MODE
    );
    Set<Id> siteIds = new Map<Id, Mrch_Site__c>(sites).keySet();

    Map<Id, Svc_Win__c> hoursToday = hoursTodayBySite(siteIds);
    Map<Id, List<Gst_Fdbk__c>> reviewsBySite = publishedReviewsBySite(siteIds);
    Time nowLocal = localNow().timeGmt();

    List<RestaurantItem> open = new List<RestaurantItem>();
    List<RestaurantItem> closed = new List<RestaurantItem>();
    for (Mrch_Site__c site : sites) {
      Svc_Win__c window = hoursToday.get(site.Id);
      Boolean openNow = window != null && isOpen(window.Opn__c, window.Cls__c, nowLocal);
      RestaurantItem item = new RestaurantItem(
        site,
        diner == null ? null : Location.getDistance(site.Geo_Pt__c, diner, 'km'),
        window,
        openNow,
        reviewsBySite.get(site.Id)
      );
      (openNow ? open : closed).add(item);
    }
    // Open restaurants first; each group keeps the query order (nearest first, or by name).
    open.addAll(closed);
    return open;
  }

  private static Map<Id, Svc_Win__c> hoursTodayBySite(Set<Id> siteIds) {
    Date today = localNow().dateGmt();
    String weekday = WEEKDAYS[Math.mod(Date.newInstance(1900, 1, 7).daysBetween(today), 7)];
    Map<Id, Svc_Win__c> bySite = new Map<Id, Svc_Win__c>();
    for (Svc_Win__c window : [
      SELECT Site__c, Opn__c, Cls__c
      FROM Svc_Win__c
      WHERE Site__c IN :siteIds AND Wkday__c = :weekday AND Is_Arch__c = FALSE
      WITH USER_MODE
    ]) {
      bySite.put(window.Site__c, window);
    }
    return bySite;
  }

  private static Map<Id, List<Gst_Fdbk__c>> publishedReviewsBySite(Set<Id> siteIds) {
    Map<Id, List<Gst_Fdbk__c>> bySite = new Map<Id, List<Gst_Fdbk__c>>();
    // Is_Pub__c: approved by moderation to be shown publicly. Never return unpublished feedback.
    for (Gst_Fdbk__c review : [
      SELECT Site__c, Stars__c, Cmnt__c
      FROM Gst_Fdbk__c
      WHERE Site__c IN :siteIds AND Is_Pub__c = TRUE AND Is_Arch__c = FALSE
      WITH USER_MODE
      ORDER BY CreatedDate DESC
    ]) {
      if (!bySite.containsKey(review.Site__c)) {
        bySite.put(review.Site__c, new List<Gst_Fdbk__c>());
      }
      bySite.get(review.Site__c).add(review);
    }
    return bySite;
  }

  /**
   * A Datetime whose GMT parts hold the running user's local date and time.
   */
  private static Datetime localNow() {
    String userZone = UserInfo.getTimeZone().getID();
    return Datetime.valueOfGmt(Datetime.now().format('yyyy-MM-dd HH:mm:ss', userZone));
  }

  /**
   * Open between opens (inclusive) and closes (exclusive). If closes is earlier than opens,
   * the window runs past midnight.
   */
  @TestVisible
  private static Boolean isOpen(Time opens, Time closes, Time now) {
    if (opens == null || closes == null || now == null) {
      return false;
    }
    Integer openMin = minutes(opens);
    Integer closeMin = minutes(closes);
    Integer nowMin = minutes(now);
    return openMin <= closeMin ? (nowMin >= openMin && nowMin < closeMin) : (nowMin >= openMin || nowMin < closeMin);
  }

  private static Integer minutes(Time t) {
    return t.hour() * 60 + t.minute();
  }

  private static String formatTime(Time t) {
    return Datetime.newInstanceGmt(Date.today(), t).formatGmt('h:mm a');
  }

  /**
   * Input parameters for the invocable action
   */
  global class Input {
    @InvocableVariable(
      label='City'
      description='City to search in, for example Seattle. Ask the diner for their city if you do not know it.'
    )
    public String city;

    @InvocableVariable(label='Latitude' description='Optional. Latitude of the diner, to sort by distance')
    public Decimal latitude;

    @InvocableVariable(label='Longitude' description='Optional. Longitude of the diner, to sort by distance')
    public Decimal longitude;

    @InvocableVariable(label='Max Distance (km)' description='Search radius in kilometers. Defaults to 10.')
    public Decimal maxDistanceKm;
  }

  /**
   * Response from the invocable action
   */
  global class Output {
    @InvocableVariable(label='Success' description='Whether the operation was successful')
    public Boolean isSuccess;

    @InvocableVariable(label='Message' description='Success or error message')
    public String message;

    @InvocableVariable(label='Restaurants' description='Nearby restaurants and related metadata')
    public ResultWrapper results;
  }

  global class ResultWrapper {
    public ResultWrapper() {
    }
    public ResultWrapper(List<RestaurantItem> restaurantItems) {
      this.items = restaurantItems;
      this.restaurantCount = restaurantItems.size();
    }

    @InvocableVariable
    public Integer restaurantCount;
    @InvocableVariable
    public List<RestaurantItem> items;
  }

  global class RestaurantItem {
    public RestaurantItem() {
    }
    public RestaurantItem(Mrch_Site__c site, Double distanceKm, Svc_Win__c window, Boolean isOpen, List<Gst_Fdbk__c> reviews) {
      this.name = site.Name;
      List<String> addressParts = new List<String>();
      for (String part : new List<String>{ site.Str_Addr__c, site.Cty__c }) {
        if (String.isNotBlank(part)) {
          addressParts.add(part);
        }
      }
      this.address = String.join(addressParts, ', ');
      this.phone = site.Ph__c;
      this.distanceLabel = distanceKm == null ? null : Decimal.valueOf(distanceKm).setScale(1) + ' km away';
      this.statusLabel = isOpen ? 'Open now' : 'Closed';
      this.hoursToday = window == null ? 'No hours today' : formatTime(window.Opn__c) + ' – ' + formatTime(window.Cls__c);

      Integer reviewTotal = reviews == null ? 0 : reviews.size();
      if (reviewTotal == 0) {
        this.ratingLabel = 'No reviews yet';
        return;
      }
      Decimal starTotal = 0;
      for (Gst_Fdbk__c review : reviews) {
        starTotal += review.Stars__c == null ? 0 : review.Stars__c;
        if (this.latestReview == null && String.isNotBlank(review.Cmnt__c)) {
          this.latestReview = review.Cmnt__c;
        }
      }
      this.ratingLabel = '★ ' + (starTotal / reviewTotal).setScale(1) + ' · ' + reviewTotal + (reviewTotal == 1 ? ' review' : ' reviews');
    }

    @InvocableVariable
    public String name;
    @InvocableVariable
    public String address;
    @InvocableVariable
    public String phone;
    @InvocableVariable
    public String distanceLabel;
    @InvocableVariable
    public String statusLabel;
    @InvocableVariable
    public String hoursToday;
    @InvocableVariable
    public String ratingLabel;
    @InvocableVariable
    public String latestReview;
  }
}