nonisolated enum Queries {
    static let projects = """
    query {
      viewer {
        id login name avatarUrl
        projectsV2(first: 50) { nodes { id title number closed } }
        organizations(first: 50) { nodes { login projectsV2(first: 50) { nodes { id title number closed } } } }
      }
    }
    """

    static let organizationProjects = """
    query($organization: String!) {
      viewer { id login name avatarUrl }
      organization(login: $organization) { login projectsV2(first: 50) { nodes { id title number closed } } }
    }
    """

    static let viewer = "query { viewer { id login name avatarUrl } }"

    static let project = """
    query($id: ID!) {
      node(id: $id) {
        ... on ProjectV2 {
          id title number url viewerCanUpdate
          owner { ... on Organization { login } ... on User { login } }
          repositories(first: 50) { nodes { nameWithOwner } }
          items(first: 1) { totalCount }
          fields(first: 50) {
            nodes {
              ... on ProjectV2FieldCommon { id name dataType }
              ... on ProjectV2Field { isIssueField issueField { ...IssueFieldID } }
              ... on ProjectV2SingleSelectField { isIssueField issueField { ...IssueFieldID } options { id name color } }
              ... on ProjectV2IterationField {
                configuration {
                  iterations { id title startDate duration }
                  completedIterations { id title startDate duration }
                }
              }
            }
          }
          views(first: 50) {
            nodes {
              id name layout filter
              groupByFields(first: 1) { nodes { ... on ProjectV2FieldCommon { id } } }
              verticalGroupByFields(first: 1) { nodes { ... on ProjectV2FieldCommon { id } } }
              sortByFields(first: 5) { nodes { direction field { ... on ProjectV2FieldCommon { id } } } }
              fields(first: 30) { nodes { ... on ProjectV2FieldCommon { id } } }
            }
          }
        }
      }
    }
    fragment IssueFieldID on IssueFields {
      ... on IssueFieldNumber { id }
      ... on IssueFieldDate { id }
      ... on IssueFieldText { id }
      ... on IssueFieldSingleSelect { id options { id name optionColor: color } }
    }
    """

    static let items = """
    query($id: ID!, $filter: String, $after: String) {
      node(id: $id) {
        ... on ProjectV2 {
          items(first: 100, after: $after, query: $filter) {
            totalCount
            pageInfo { hasNextPage endCursor }
            nodes { ...Item }
          }
        }
      }
    }
    \(item)
    """

    static let itemCount = "query($id: ID!) { node(id: $id) { ... on ProjectV2 { items(first: 1) { totalCount } } } }"

    static let singleItem = "query($id: ID!) { node(id: $id) { ...Item } }\n\(item)"

    // GitHub charges for what a query could return. A list inside `fieldValues` counts 50 times per card, so
    // linked pull requests are asked for by name instead. That makes a page of cards many times cheaper.
    private static let item = """
    fragment FieldID on ProjectV2FieldConfiguration { ... on ProjectV2FieldCommon { id } }
    fragment Person on User { id login name avatarUrl }
    fragment Item on ProjectV2Item {
      id type
      linkedPullRequests: fieldValueByName(name: "Linked pull requests") {
        ... on ProjectV2ItemFieldPullRequestValue { pullRequests(first: 5) { nodes { number url state isDraft } } }
      }
      fieldValues(first: 50) {
        nodes {
          ... on ProjectV2ItemFieldSingleSelectValue { optionId field { ...FieldID } }
          ... on ProjectV2ItemFieldIterationValue { iterationId field { ...FieldID } }
          ... on ProjectV2ItemFieldNumberValue { number field { ...FieldID } }
          ... on ProjectV2ItemFieldDateValue { date field { ...FieldID } }
          ... on ProjectV2ItemFieldTextValue { text field { ...FieldID } }
          ... on ProjectV2ItemIssueFieldValue {
            field { ...FieldID }
            issueFieldValue {
              ... on IssueFieldNumberValue { number: value }
              ... on IssueFieldDateValue { date: value }
              ... on IssueFieldTextValue { text: value }
              ... on IssueFieldSingleSelectValue { optionId }
            }
          }
        }
      }
      content {
        __typename
        ... on DraftIssue { id title createdAt updatedAt draftAssignees: assignees(first: 10) { nodes { ...Person } } }
        ... on Issue {
          id number title url createdAt updatedAt closedAt
          issueState: state
          stateReason
          issueType { id name color }
          repository { nameWithOwner }
          milestone { title }
          parent { id number title }
          assignees(first: 10) { nodes { ...Person } }
          labels(first: 30) { nodes { id name color } }
          subIssuesSummary { total completed }
          comments { totalCount }
        }
        ... on PullRequest {
          id number title url createdAt updatedAt closedAt isDraft
          pullRequestState: state
          repository { nameWithOwner }
          milestone { title }
          assignees(first: 10) { nodes { ...Person } }
          labels(first: 30) { nodes { id name color } }
          comments { totalCount }
        }
      }
    }
    """

    static let detail = """
    query($id: ID!) {
      node(id: $id) {
        ... on DraftIssue { body bodyHTML creator { ...Author } }
        ... on Issue {
          body bodyHTML viewerCanUpdate author { ...Author }
          subIssues(first: 100) { nodes { id number title state url } }
          comments(last: 50) { ...Comments }
        }
        ... on PullRequest { body bodyHTML viewerCanUpdate author { ...Author } comments(last: 50) { ...Comments } }
      }
    }
    fragment Comments on IssueCommentConnection {
      totalCount
      nodes { id body bodyHTML createdAt viewerCanUpdate author { ...Author } }
    }
    fragment Author on Actor { login avatarUrl }
    """

    static let body = "query($id: ID!) { node(id: $id) { ... on Issue { body } ... on DraftIssue { body } } }"

    static let repository = """
    query($owner: String!, $name: String!) {
      repository(owner: $owner, name: $name) {
        id nameWithOwner
        labels(first: 100, orderBy: { field: NAME, direction: ASC }) { nodes { id name color } }
        assignableUsers(first: 100) { nodes { id login name avatarUrl } }
        issueTypes(first: 50) { nodes { id name color } }
      }
    }
    """

    static let myRepositories = """
    query {
      viewer {
        repositories(first: 100, affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], orderBy: { field: PUSHED_AT, direction: DESC }) {
          nodes { nameWithOwner hasIssuesEnabled isArchived }
        }
      }
    }
    """

    static let organizationRepositories = """
    query($organization: String!) {
      organization(login: $organization) {
        repositories(first: 100, orderBy: { field: PUSHED_AT, direction: DESC }) { nodes { nameWithOwner hasIssuesEnabled isArchived } }
      }
    }
    """
}

/// Every change the app can make. Each takes a single `$input`.
nonisolated enum Mutation: String, CaseIterable, Sendable {
    case updateProjectV2ItemFieldValue, clearProjectV2ItemFieldValue, setIssueFieldValue
    case updateIssue, updateProjectV2DraftIssue, updateIssueIssueType, closeIssue, reopenIssue
    case addLabelsToLabelable, removeLabelsFromLabelable, addAssigneesToAssignable, removeAssigneesFromAssignable
    case addComment, updateIssueComment, deleteIssueComment
    case createIssue, addProjectV2DraftIssue, addProjectV2ItemById
    case archiveProjectV2Item, unarchiveProjectV2Item, updateProjectV2ItemPosition
    case createProjectV2View, updateProjectV2View

    private var inputType: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() + "Input" }

    /// What the app needs back. Most changes only need to have worked.
    private var result: String {
        switch self {
        case .createIssue: "issue { id }"
        case .addProjectV2DraftIssue: "projectItem { id }"
        case .addProjectV2ItemById: "item { id }"
        case .createProjectV2View: "projectV2View { id }"
        default: "clientMutationId"
        }
    }

    var query: String { "mutation($input: \(inputType)!) { \(rawValue)(input: $input) { \(result) } }" }
}
