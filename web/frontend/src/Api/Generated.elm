module Api.Generated exposing(..)

import Json.Decode
import Json.Encode exposing (Value)
-- The following module comes from bartavelle/json-helpers
import Json.Helpers exposing (..)
import Dict exposing (Dict)
import Set
import Http
import String
import Url.Builder

type alias PlanReq  = String

jsonDecPlanReq : Json.Decode.Decoder ( PlanReq )
jsonDecPlanReq =
    Json.Decode.string

jsonEncPlanReq : PlanReq -> Value
jsonEncPlanReq  val = Json.Encode.string val



type MarketChoice  =
    AnyMarket 
    | NewOnly 
    | UsedOnly 

jsonDecMarketChoice : Json.Decode.Decoder ( MarketChoice )
jsonDecMarketChoice = 
    let jsonDecDictMarketChoice = Dict.fromList [("AnyMarket", AnyMarket), ("NewOnly", NewOnly), ("UsedOnly", UsedOnly)]
    in  decodeSumUnaries "MarketChoice" jsonDecDictMarketChoice

jsonEncMarketChoice : MarketChoice -> Value
jsonEncMarketChoice  val =
    case val of
        AnyMarket -> Json.Encode.string "AnyMarket"
        NewOnly -> Json.Encode.string "NewOnly"
        UsedOnly -> Json.Encode.string "UsedOnly"



type alias Plan  =
   { terms: (List String)
   , market: MarketChoice
   , minPrice: (Maybe Int)
   , maxPrice: (Maybe Int)
   , has: (List String)
   , lacks: (List String)
   , smart: (Maybe String)
   }

jsonDecPlan : Json.Decode.Decoder ( Plan )
jsonDecPlan =
   Json.Decode.succeed Plan
   |> required "terms" (Json.Decode.list (Json.Decode.string))
   |> required "market" (jsonDecMarketChoice)
   |> fnullable "minPrice" (Json.Decode.int)
   |> fnullable "maxPrice" (Json.Decode.int)
   |> required "has" (Json.Decode.list (Json.Decode.string))
   |> required "lacks" (Json.Decode.list (Json.Decode.string))
   |> fnullable "smart" (Json.Decode.string)

jsonEncPlan : Plan -> Value
jsonEncPlan  val =
   Json.Encode.object
   [ ("terms", (Json.Encode.list Json.Encode.string) val.terms)
   , ("market", jsonEncMarketChoice val.market)
   , ("minPrice", (maybeEncode (Json.Encode.int)) val.minPrice)
   , ("maxPrice", (maybeEncode (Json.Encode.int)) val.maxPrice)
   , ("has", (Json.Encode.list Json.Encode.string) val.has)
   , ("lacks", (Json.Encode.list Json.Encode.string) val.lacks)
   , ("smart", (maybeEncode (Json.Encode.string)) val.smart)
   ]



type alias Interpretation  =
   { plan: Plan
   , by: (Maybe String)
   , note: (Maybe String)
   }

jsonDecInterpretation : Json.Decode.Decoder ( Interpretation )
jsonDecInterpretation =
   Json.Decode.succeed Interpretation
   |> required "plan" (jsonDecPlan)
   |> fnullable "by" (Json.Decode.string)
   |> fnullable "note" (Json.Decode.string)

jsonEncInterpretation : Interpretation -> Value
jsonEncInterpretation  val =
   Json.Encode.object
   [ ("plan", jsonEncPlan val.plan)
   , ("by", (maybeEncode (Json.Encode.string)) val.by)
   , ("note", (maybeEncode (Json.Encode.string)) val.note)
   ]



type Market  =
    New 
    | Used 

jsonDecMarket : Json.Decode.Decoder ( Market )
jsonDecMarket = 
    let jsonDecDictMarket = Dict.fromList [("New", New), ("Used", Used)]
    in  decodeSumUnaries "Market" jsonDecDictMarket

jsonEncMarket : Market -> Value
jsonEncMarket  val =
    case val of
        New -> Json.Encode.string "New"
        Used -> Json.Encode.string "Used"



type Frame  =
    BuyNow 
    | Bidding 
    | Flawed 
    | Secondhand 
    | Gone 

jsonDecFrame : Json.Decode.Decoder ( Frame )
jsonDecFrame = 
    let jsonDecDictFrame = Dict.fromList [("BuyNow", BuyNow), ("Bidding", Bidding), ("Flawed", Flawed), ("Secondhand", Secondhand), ("Gone", Gone)]
    in  decodeSumUnaries "Frame" jsonDecDictFrame

jsonEncFrame : Frame -> Value
jsonEncFrame  val =
    case val of
        BuyNow -> Json.Encode.string "BuyNow"
        Bidding -> Json.Encode.string "Bidding"
        Flawed -> Json.Encode.string "Flawed"
        Secondhand -> Json.Encode.string "Secondhand"
        Gone -> Json.Encode.string "Gone"



type Checking  =
    NotRead 
    | Waiting 
    | Confirmed 
    | Partial 
    | Unread 

jsonDecChecking : Json.Decode.Decoder ( Checking )
jsonDecChecking = 
    let jsonDecDictChecking = Dict.fromList [("NotRead", NotRead), ("Waiting", Waiting), ("Confirmed", Confirmed), ("Partial", Partial), ("Unread", Unread)]
    in  decodeSumUnaries "Checking" jsonDecDictChecking

jsonEncChecking : Checking -> Value
jsonEncChecking  val =
    case val of
        NotRead -> Json.Encode.string "NotRead"
        Waiting -> Json.Encode.string "Waiting"
        Confirmed -> Json.Encode.string "Confirmed"
        Partial -> Json.Encode.string "Partial"
        Unread -> Json.Encode.string "Unread"



type alias Finding  =
   { url: String
   , site: String
   , siteName: String
   , category: String
   , icon: (Maybe String)
   , name: (Maybe String)
   , image: (Maybe String)
   , payable: (Maybe Int)
   , priceIncl: (Maybe Int)
   , priceExcl: (Maybe Int)
   , atLeast: (Maybe Int)
   , points: (Maybe Int)
   , pointsSignedIn: Bool
   , shipping: String
   , stock: String
   , condition: (Maybe String)
   , seller: (Maybe String)
   , frame: Frame
   , checking: Checking
   , checkingNote: (Maybe String)
   , bids: (Maybe Int)
   , endsAt: (Maybe String)
   , duplicates: (List String)
   , notes: (List String)
   , at: String
   }

jsonDecFinding : Json.Decode.Decoder ( Finding )
jsonDecFinding =
   Json.Decode.succeed Finding
   |> required "url" (Json.Decode.string)
   |> required "site" (Json.Decode.string)
   |> required "siteName" (Json.Decode.string)
   |> required "category" (Json.Decode.string)
   |> fnullable "icon" (Json.Decode.string)
   |> fnullable "name" (Json.Decode.string)
   |> fnullable "image" (Json.Decode.string)
   |> fnullable "payable" (Json.Decode.int)
   |> fnullable "priceIncl" (Json.Decode.int)
   |> fnullable "priceExcl" (Json.Decode.int)
   |> fnullable "atLeast" (Json.Decode.int)
   |> fnullable "points" (Json.Decode.int)
   |> required "pointsSignedIn" (Json.Decode.bool)
   |> required "shipping" (Json.Decode.string)
   |> required "stock" (Json.Decode.string)
   |> fnullable "condition" (Json.Decode.string)
   |> fnullable "seller" (Json.Decode.string)
   |> required "frame" (jsonDecFrame)
   |> required "checking" (jsonDecChecking)
   |> fnullable "checkingNote" (Json.Decode.string)
   |> fnullable "bids" (Json.Decode.int)
   |> fnullable "endsAt" (Json.Decode.string)
   |> required "duplicates" (Json.Decode.list (Json.Decode.string))
   |> required "notes" (Json.Decode.list (Json.Decode.string))
   |> required "at" (Json.Decode.string)

jsonEncFinding : Finding -> Value
jsonEncFinding  val =
   Json.Encode.object
   [ ("url", Json.Encode.string val.url)
   , ("site", Json.Encode.string val.site)
   , ("siteName", Json.Encode.string val.siteName)
   , ("category", Json.Encode.string val.category)
   , ("icon", (maybeEncode (Json.Encode.string)) val.icon)
   , ("name", (maybeEncode (Json.Encode.string)) val.name)
   , ("image", (maybeEncode (Json.Encode.string)) val.image)
   , ("payable", (maybeEncode (Json.Encode.int)) val.payable)
   , ("priceIncl", (maybeEncode (Json.Encode.int)) val.priceIncl)
   , ("priceExcl", (maybeEncode (Json.Encode.int)) val.priceExcl)
   , ("atLeast", (maybeEncode (Json.Encode.int)) val.atLeast)
   , ("points", (maybeEncode (Json.Encode.int)) val.points)
   , ("pointsSignedIn", Json.Encode.bool val.pointsSignedIn)
   , ("shipping", Json.Encode.string val.shipping)
   , ("stock", Json.Encode.string val.stock)
   , ("condition", (maybeEncode (Json.Encode.string)) val.condition)
   , ("seller", (maybeEncode (Json.Encode.string)) val.seller)
   , ("frame", jsonEncFrame val.frame)
   , ("checking", jsonEncChecking val.checking)
   , ("checkingNote", (maybeEncode (Json.Encode.string)) val.checkingNote)
   , ("bids", (maybeEncode (Json.Encode.int)) val.bids)
   , ("endsAt", (maybeEncode (Json.Encode.string)) val.endsAt)
   , ("duplicates", (Json.Encode.list Json.Encode.string) val.duplicates)
   , ("notes", (Json.Encode.list Json.Encode.string) val.notes)
   , ("at", Json.Encode.string val.at)
   ]



type StatusKind  =
    Pending 
    | Found 
    | Zero 
    | Blocked 
    | Stopped 
    | Unreadable 
    | TimedOut 
    | Failed 
    | OutOfScope 
    | NeedsBrowser 
    | BlockedBefore 
    | StoppedBefore 

jsonDecStatusKind : Json.Decode.Decoder ( StatusKind )
jsonDecStatusKind = 
    let jsonDecDictStatusKind = Dict.fromList [("Pending", Pending), ("Found", Found), ("Zero", Zero), ("Blocked", Blocked), ("Stopped", Stopped), ("Unreadable", Unreadable), ("TimedOut", TimedOut), ("Failed", Failed), ("OutOfScope", OutOfScope), ("NeedsBrowser", NeedsBrowser), ("BlockedBefore", BlockedBefore), ("StoppedBefore", StoppedBefore)]
    in  decodeSumUnaries "StatusKind" jsonDecDictStatusKind

jsonEncStatusKind : StatusKind -> Value
jsonEncStatusKind  val =
    case val of
        Pending -> Json.Encode.string "Pending"
        Found -> Json.Encode.string "Found"
        Zero -> Json.Encode.string "Zero"
        Blocked -> Json.Encode.string "Blocked"
        Stopped -> Json.Encode.string "Stopped"
        Unreadable -> Json.Encode.string "Unreadable"
        TimedOut -> Json.Encode.string "TimedOut"
        Failed -> Json.Encode.string "Failed"
        OutOfScope -> Json.Encode.string "OutOfScope"
        NeedsBrowser -> Json.Encode.string "NeedsBrowser"
        BlockedBefore -> Json.Encode.string "BlockedBefore"
        StoppedBefore -> Json.Encode.string "StoppedBefore"



type alias Coverage  =
   { site: String
   , siteName: String
   , category: String
   , icon: (Maybe String)
   , term: String
   , market: Market
   , status: StatusKind
   , statusText: String
   , found: Int
   , links: (List String)
   }

jsonDecCoverage : Json.Decode.Decoder ( Coverage )
jsonDecCoverage =
   Json.Decode.succeed Coverage
   |> required "site" (Json.Decode.string)
   |> required "siteName" (Json.Decode.string)
   |> required "category" (Json.Decode.string)
   |> fnullable "icon" (Json.Decode.string)
   |> required "term" (Json.Decode.string)
   |> required "market" (jsonDecMarket)
   |> required "status" (jsonDecStatusKind)
   |> required "statusText" (Json.Decode.string)
   |> required "found" (Json.Decode.int)
   |> required "links" (Json.Decode.list (Json.Decode.string))

jsonEncCoverage : Coverage -> Value
jsonEncCoverage  val =
   Json.Encode.object
   [ ("site", Json.Encode.string val.site)
   , ("siteName", Json.Encode.string val.siteName)
   , ("category", Json.Encode.string val.category)
   , ("icon", (maybeEncode (Json.Encode.string)) val.icon)
   , ("term", Json.Encode.string val.term)
   , ("market", jsonEncMarket val.market)
   , ("status", jsonEncStatusKind val.status)
   , ("statusText", Json.Encode.string val.statusText)
   , ("found", Json.Encode.int val.found)
   , ("links", (Json.Encode.list Json.Encode.string) val.links)
   ]



type alias Excluded  =
   { by: String
   , count: Int
   }

jsonDecExcluded : Json.Decode.Decoder ( Excluded )
jsonDecExcluded =
   Json.Decode.succeed Excluded
   |> required "by" (Json.Decode.string)
   |> required "count" (Json.Decode.int)

jsonEncExcluded : Excluded -> Value
jsonEncExcluded  val =
   Json.Encode.object
   [ ("by", Json.Encode.string val.by)
   , ("count", Json.Encode.int val.count)
   ]



type alias Tally  =
   { sighted: Int
   , accepted: Int
   , excluded: (List Excluded)
   , excludedAfterRead: (List Excluded)
   , toRead: Int
   , readDone: Int
   }

jsonDecTally : Json.Decode.Decoder ( Tally )
jsonDecTally =
   Json.Decode.succeed Tally
   |> required "sighted" (Json.Decode.int)
   |> required "accepted" (Json.Decode.int)
   |> required "excluded" (Json.Decode.list (jsonDecExcluded))
   |> required "excludedAfterRead" (Json.Decode.list (jsonDecExcluded))
   |> required "toRead" (Json.Decode.int)
   |> required "readDone" (Json.Decode.int)

jsonEncTally : Tally -> Value
jsonEncTally  val =
   Json.Encode.object
   [ ("sighted", Json.Encode.int val.sighted)
   , ("accepted", Json.Encode.int val.accepted)
   , ("excluded", (Json.Encode.list jsonEncExcluded) val.excluded)
   , ("excludedAfterRead", (Json.Encode.list jsonEncExcluded) val.excludedAfterRead)
   , ("toRead", Json.Encode.int val.toRead)
   , ("readDone", Json.Encode.int val.readDone)
   ]



type alias Started  =
   { coverage: (List Coverage)
   , catalog: Int
   }

jsonDecStarted : Json.Decode.Decoder ( Started )
jsonDecStarted =
   Json.Decode.succeed Started
   |> required "coverage" (Json.Decode.list (jsonDecCoverage))
   |> required "catalog" (Json.Decode.int)

jsonEncStarted : Started -> Value
jsonEncStarted  val =
   Json.Encode.object
   [ ("coverage", (Json.Encode.list jsonEncCoverage) val.coverage)
   , ("catalog", Json.Encode.int val.catalog)
   ]



type alias Changed  =
   { upsert: (List Finding)
   , remove: (List String)
   , coverage: (List Coverage)
   , tally: Tally
   }

jsonDecChanged : Json.Decode.Decoder ( Changed )
jsonDecChanged =
   Json.Decode.succeed Changed
   |> required "upsert" (Json.Decode.list (jsonDecFinding))
   |> required "remove" (Json.Decode.list (Json.Decode.string))
   |> required "coverage" (Json.Decode.list (jsonDecCoverage))
   |> required "tally" (jsonDecTally)

jsonEncChanged : Changed -> Value
jsonEncChanged  val =
   Json.Encode.object
   [ ("upsert", (Json.Encode.list jsonEncFinding) val.upsert)
   , ("remove", (Json.Encode.list Json.Encode.string) val.remove)
   , ("coverage", (Json.Encode.list jsonEncCoverage) val.coverage)
   , ("tally", jsonEncTally val.tally)
   ]



type alias Failure  = String

jsonDecFailure : Json.Decode.Decoder ( Failure )
jsonDecFailure =
    Json.Decode.string

jsonEncFailure : Failure -> Value
jsonEncFailure  val = Json.Encode.string val



type SearchEvent  =
    EvStarted Started
    | EvChanged Changed
    | EvFinished Tally
    | EvFailed Failure
    | EvBeat 

jsonDecSearchEvent : Json.Decode.Decoder ( SearchEvent )
jsonDecSearchEvent =
    let jsonDecDictSearchEvent = Dict.fromList
            [ ("EvStarted", Json.Decode.lazy (\_ -> Json.Decode.map EvStarted (jsonDecStarted)))
            , ("EvChanged", Json.Decode.lazy (\_ -> Json.Decode.map EvChanged (jsonDecChanged)))
            , ("EvFinished", Json.Decode.lazy (\_ -> Json.Decode.map EvFinished (jsonDecTally)))
            , ("EvFailed", Json.Decode.lazy (\_ -> Json.Decode.map EvFailed (jsonDecFailure)))
            , ("EvBeat", Json.Decode.lazy (\_ -> Json.Decode.succeed EvBeat))
            ]
    in  decodeSumObjectWithSingleField  "SearchEvent" jsonDecDictSearchEvent

jsonEncSearchEvent : SearchEvent -> Value
jsonEncSearchEvent  val =
    let keyval v = case v of
                    EvStarted v1 -> ("EvStarted", encodeValue (jsonEncStarted v1))
                    EvChanged v1 -> ("EvChanged", encodeValue (jsonEncChanged v1))
                    EvFinished v1 -> ("EvFinished", encodeValue (jsonEncTally v1))
                    EvFailed v1 -> ("EvFailed", encodeValue (jsonEncFailure v1))
                    EvBeat  -> ("EvBeat", encodeValue (Json.Encode.list identity []))
    in encodeSumObjectWithSingleField keyval val



type alias ConcludeReq  =
   { asked: String
   , plan: Plan
   , findings: (List Finding)
   , total: Int
   }

jsonDecConcludeReq : Json.Decode.Decoder ( ConcludeReq )
jsonDecConcludeReq =
   Json.Decode.succeed ConcludeReq
   |> required "asked" (Json.Decode.string)
   |> required "plan" (jsonDecPlan)
   |> required "findings" (Json.Decode.list (jsonDecFinding))
   |> required "total" (Json.Decode.int)

jsonEncConcludeReq : ConcludeReq -> Value
jsonEncConcludeReq  val =
   Json.Encode.object
   [ ("asked", Json.Encode.string val.asked)
   , ("plan", jsonEncPlan val.plan)
   , ("findings", (Json.Encode.list jsonEncFinding) val.findings)
   , ("total", Json.Encode.int val.total)
   ]



type Part  =
    Say String
    | Mention String

jsonDecPart : Json.Decode.Decoder ( Part )
jsonDecPart =
    let jsonDecDictPart = Dict.fromList
            [ ("Say", Json.Decode.lazy (\_ -> Json.Decode.map Say (Json.Decode.string)))
            , ("Mention", Json.Decode.lazy (\_ -> Json.Decode.map Mention (Json.Decode.string)))
            ]
    in  decodeSumObjectWithSingleField  "Part" jsonDecDictPart

jsonEncPart : Part -> Value
jsonEncPart  val =
    let keyval v = case v of
                    Say v1 -> ("Say", encodeValue (Json.Encode.string v1))
                    Mention v1 -> ("Mention", encodeValue (Json.Encode.string v1))
    in encodeSumObjectWithSingleField keyval val



type alias Conclusion  =
   { paragraphs: (List (List Part))
   , by: (Maybe String)
   , note: (Maybe String)
   }

jsonDecConclusion : Json.Decode.Decoder ( Conclusion )
jsonDecConclusion =
   Json.Decode.succeed Conclusion
   |> required "paragraphs" (Json.Decode.list (Json.Decode.list (jsonDecPart)))
   |> fnullable "by" (Json.Decode.string)
   |> fnullable "note" (Json.Decode.string)

jsonEncConclusion : Conclusion -> Value
jsonEncConclusion  val =
   Json.Encode.object
   [ ("paragraphs", (Json.Encode.list (Json.Encode.list jsonEncPart)) val.paragraphs)
   , ("by", (maybeEncode (Json.Encode.string)) val.by)
   , ("note", (maybeEncode (Json.Encode.string)) val.note)
   ]



type alias SaveReq  =
   { asked: String
   , interpretation: Interpretation
   , findings: (List Finding)
   , coverage: (List Coverage)
   , tally: (Maybe Tally)
   , conclusion: (Maybe Conclusion)
   }

jsonDecSaveReq : Json.Decode.Decoder ( SaveReq )
jsonDecSaveReq =
   Json.Decode.succeed SaveReq
   |> required "asked" (Json.Decode.string)
   |> required "interpretation" (jsonDecInterpretation)
   |> required "findings" (Json.Decode.list (jsonDecFinding))
   |> required "coverage" (Json.Decode.list (jsonDecCoverage))
   |> fnullable "tally" (jsonDecTally)
   |> fnullable "conclusion" (jsonDecConclusion)

jsonEncSaveReq : SaveReq -> Value
jsonEncSaveReq  val =
   Json.Encode.object
   [ ("asked", Json.Encode.string val.asked)
   , ("interpretation", jsonEncInterpretation val.interpretation)
   , ("findings", (Json.Encode.list jsonEncFinding) val.findings)
   , ("coverage", (Json.Encode.list jsonEncCoverage) val.coverage)
   , ("tally", (maybeEncode (jsonEncTally)) val.tally)
   , ("conclusion", (maybeEncode (jsonEncConclusion)) val.conclusion)
   ]



type alias SavedMeta  =
   { id: String
   , asked: String
   , savedAt: String
   , count: Int
   , cheapest: (Maybe Int)
   }

jsonDecSavedMeta : Json.Decode.Decoder ( SavedMeta )
jsonDecSavedMeta =
   Json.Decode.succeed SavedMeta
   |> required "id" (Json.Decode.string)
   |> required "asked" (Json.Decode.string)
   |> required "savedAt" (Json.Decode.string)
   |> required "count" (Json.Decode.int)
   |> fnullable "cheapest" (Json.Decode.int)

jsonEncSavedMeta : SavedMeta -> Value
jsonEncSavedMeta  val =
   Json.Encode.object
   [ ("id", Json.Encode.string val.id)
   , ("asked", Json.Encode.string val.asked)
   , ("savedAt", Json.Encode.string val.savedAt)
   , ("count", Json.Encode.int val.count)
   , ("cheapest", (maybeEncode (Json.Encode.int)) val.cheapest)
   ]



type alias Saved  =
   { meta: SavedMeta
   , search: SaveReq
   }

jsonDecSaved : Json.Decode.Decoder ( Saved )
jsonDecSaved =
   Json.Decode.succeed Saved
   |> required "meta" (jsonDecSavedMeta)
   |> required "search" (jsonDecSaveReq)

jsonEncSaved : Saved -> Value
jsonEncSaved  val =
   Json.Encode.object
   [ ("meta", jsonEncSavedMeta val.meta)
   , ("search", jsonEncSaveReq val.search)
   ]


postApiPlan : PlanReq -> (Result Http.Error  (Interpretation)  -> msg) -> Cmd msg
postApiPlan body toMsg =
    let
        params =
            List.filterMap identity
            (List.concat
                [])
    in
        Http.request
            { method =
                "POST"
            , headers =
                []
            , url =
                Url.Builder.crossOrigin ""
                    [ "api"
                    , "plan"
                    ]
                    params
            , body =
                Http.jsonBody (jsonEncPlanReq body)
            , expect =
                Http.expectJson toMsg jsonDecInterpretation
            , timeout =
                Nothing
            , tracker =
                Nothing
            }

postApiConclude : ConcludeReq -> (Result Http.Error  (Conclusion)  -> msg) -> Cmd msg
postApiConclude body toMsg =
    let
        params =
            List.filterMap identity
            (List.concat
                [])
    in
        Http.request
            { method =
                "POST"
            , headers =
                []
            , url =
                Url.Builder.crossOrigin ""
                    [ "api"
                    , "conclude"
                    ]
                    params
            , body =
                Http.jsonBody (jsonEncConcludeReq body)
            , expect =
                Http.expectJson toMsg jsonDecConclusion
            , timeout =
                Nothing
            , tracker =
                Nothing
            }

postApiSaved : SaveReq -> (Result Http.Error  (SavedMeta)  -> msg) -> Cmd msg
postApiSaved body toMsg =
    let
        params =
            List.filterMap identity
            (List.concat
                [])
    in
        Http.request
            { method =
                "POST"
            , headers =
                []
            , url =
                Url.Builder.crossOrigin ""
                    [ "api"
                    , "saved"
                    ]
                    params
            , body =
                Http.jsonBody (jsonEncSaveReq body)
            , expect =
                Http.expectJson toMsg jsonDecSavedMeta
            , timeout =
                Nothing
            , tracker =
                Nothing
            }

getApiSaved : (Result Http.Error  ((List SavedMeta))  -> msg) -> Cmd msg
getApiSaved toMsg =
    let
        params =
            List.filterMap identity
            (List.concat
                [])
    in
        Http.request
            { method =
                "GET"
            , headers =
                []
            , url =
                Url.Builder.crossOrigin ""
                    [ "api"
                    , "saved"
                    ]
                    params
            , body =
                Http.emptyBody
            , expect =
                Http.expectJson toMsg (Json.Decode.list (jsonDecSavedMeta))
            , timeout =
                Nothing
            , tracker =
                Nothing
            }

getApiSavedById : String -> (Result Http.Error  (Saved)  -> msg) -> Cmd msg
getApiSavedById capture_id toMsg =
    let
        params =
            List.filterMap identity
            (List.concat
                [])
    in
        Http.request
            { method =
                "GET"
            , headers =
                []
            , url =
                Url.Builder.crossOrigin ""
                    [ "api"
                    , "saved"
                    , (capture_id)
                    ]
                    params
            , body =
                Http.emptyBody
            , expect =
                Http.expectJson toMsg jsonDecSaved
            , timeout =
                Nothing
            , tracker =
                Nothing
            }

deleteApiSavedById : String -> (Result Http.Error  ((List SavedMeta))  -> msg) -> Cmd msg
deleteApiSavedById capture_id toMsg =
    let
        params =
            List.filterMap identity
            (List.concat
                [])
    in
        Http.request
            { method =
                "DELETE"
            , headers =
                []
            , url =
                Url.Builder.crossOrigin ""
                    [ "api"
                    , "saved"
                    , (capture_id)
                    ]
                    params
            , body =
                Http.emptyBody
            , expect =
                Http.expectJson toMsg (Json.Decode.list (jsonDecSavedMeta))
            , timeout =
                Nothing
            , tracker =
                Nothing
            }
